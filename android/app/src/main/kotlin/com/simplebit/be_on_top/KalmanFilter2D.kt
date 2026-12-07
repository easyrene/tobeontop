package com.simplebit.be_on_top

/**
 * A simple 2D Kalman filter for fusing GPS position with IMU-based dead reckoning.
 *
 * State vector: [lat, lon, velocityNorth (m/s), velocityEast (m/s)]
 *
 * Position is kept in degrees internally for lat/lon, but velocity and acceleration
 * are handled in meters — conversions between degrees and meters happen at the
 * edges (predict/update), using local equirectangular approximations. This is fine
 * for typical tracking ranges (city/regional scale); for very large-scale or polar
 * tracking you'd want a proper geodetic model instead.
 */
class KalmanFilter2D(
    initialLat: Double,
    initialLon: Double,
    // Tune these to your use case. Higher processNoise = trust IMU prediction less
    // (filter reacts faster to GPS corrections). Higher measurement noise = trust
    // GPS less.
    private val processNoisePosition: Double = 0.5,   // meters^2 per second of drift
    private val processNoiseVelocity: Double = 0.8    // (m/s)^2 per second of drift
) {
    companion object {
        private const val EARTH_RADIUS_M = 6_378_137.0
    }

    // State: [lat, lon, vNorth, vEast]
    private var state = doubleArrayOf(initialLat, initialLon, 0.0, 0.0)

    // 4x4 covariance matrix (uncertainty), initialized with modest confidence
    private var covariance = arrayOf(
        doubleArrayOf(25.0, 0.0, 0.0, 0.0),
        doubleArrayOf(0.0, 25.0, 0.0, 0.0),
        doubleArrayOf(0.0, 0.0, 4.0, 0.0),
        doubleArrayOf(0.0, 0.0, 0.0, 4.0)
    )

    private var lastPredictTimestampNanos: Long? = null

    data class FusedState(
        val lat: Double,
        val lon: Double,
        val velocityNorth: Double,
        val velocityEast: Double,
        val speedMps: Double,
        val headingDeg: Double
    )

    /**
     * Call this frequently (e.g. every accelerometer/gyro sample, ~20-100Hz) with
     * linear acceleration already rotated into the North/East frame (see
     * SensorFusionManager for how to derive that from device orientation).
     *
     * accelNorth/accelEast are in m/s^2, gravity-compensated.
     */
    @Synchronized
    fun predict(accelNorth: Double, accelEast: Double, timestampNanos: Long) {
        val last = lastPredictTimestampNanos
        lastPredictTimestampNanos = timestampNanos
        if (last == null) return // need two samples to get dt

        val dt = (timestampNanos - last) / 1_000_000_000.0
        if (dt <= 0.0 || dt > 1.0) return // skip absurd gaps (e.g. sensor pause)

        val (lat, lon, vN, vE) = state

        // Update velocity with acceleration
        val newVN = vN + accelNorth * dt
        val newVE = vE + accelEast * dt

        // Update position with velocity (convert meters -> degrees)
        val metersPerDegLat = metersPerDegreeLat()
        val metersPerDegLon = metersPerDegreeLon(lat)

        val newLat = lat + (vN * dt) / metersPerDegLat
        val newLon = lon + (vE * dt) / metersPerDegLon

        state = doubleArrayOf(newLat, newLon, newVN, newVE)

        // Grow uncertainty over time (process noise), scaled by dt
        covariance[0][0] += processNoisePosition * dt
        covariance[1][1] += processNoisePosition * dt
        covariance[2][2] += processNoiseVelocity * dt
        covariance[3][3] += processNoiseVelocity * dt
    }

    /**
     * Call this whenever a new GPS fix arrives. accuracyMeters should come from
     * Location.getAccuracy() (Android) — this is the 68% confidence radius.
     */
    @Synchronized
    fun updateWithGps(gpsLat: Double, gpsLon: Double, accuracyMeters: Float, gpsSpeedMps: Float?) {
        val (lat, lon, vN, vE) = state

        // Convert GPS measurement noise (accuracy) into degrees^2 for lat/lon axes
        val metersPerDegLat = metersPerDegreeLat()
        val metersPerDegLon = metersPerDegreeLon(lat)
        val measurementNoiseLat = (accuracyMeters / metersPerDegLat).let { it * it }
        val measurementNoiseLon = (accuracyMeters / metersPerDegLon).let { it * it }

        // Kalman gain for lat, lon (simple diagonal approximation — treats lat/lon/
        // velocity as independent, which is a reasonable simplification for this
        // use case and much cheaper than full matrix inversion)
        val gainLat = covariance[0][0] / (covariance[0][0] + measurementNoiseLat)
        val gainLon = covariance[1][1] / (covariance[1][1] + measurementNoiseLon)

        val correctedLat = lat + gainLat * (gpsLat - lat)
        val correctedLon = lon + gainLon * (gpsLon - lon)

        covariance[0][0] *= (1 - gainLat)
        covariance[1][1] *= (1 - gainLon)

        var correctedVN = vN
        var correctedVE = vE

        // If GPS provides a speed/bearing, optionally fold that in too (weaker
        // correction since GPS speed is itself derived/noisy at low speeds)
        if (gpsSpeedMps != null) {
            val velocityMeasurementNoise = 2.0 // (m/s)^2, tune as needed
            val gainV = covariance[2][2] / (covariance[2][2] + velocityMeasurementNoise)
            // Without a bearing we can't split into N/E components reliably, so this
            // step is optional — skip it if you don't have reliable GPS bearing.
            correctedVN = vN + gainV * 0.0 // placeholder: wire in bearing-derived vN if available
            correctedVE = vE + gainV * 0.0
            covariance[2][2] *= (1 - gainV)
            covariance[3][3] *= (1 - gainV)
        }

        state = doubleArrayOf(correctedLat, correctedLon, correctedVN, correctedVE)
    }

    @Synchronized
    fun getFusedState(): FusedState {
        val (lat, lon, vN, vE) = state
        val speed = Math.sqrt(vN * vN + vE * vE)
        val heading = (Math.toDegrees(Math.atan2(vE, vN)) + 360.0) % 360.0
        return FusedState(lat, lon, vN, vE, speed, heading)
    }

    private fun metersPerDegreeLat(): Double {
        // ~111,320 m per degree latitude, roughly constant
        return 111_320.0
    }

    private fun metersPerDegreeLon(atLat: Double): Double {
        return 111_320.0 * Math.cos(Math.toRadians(atLat))
    }
}

// Small helper for destructuring DoubleArray into 4 named components above
private operator fun DoubleArray.component1() = this[0]
private operator fun DoubleArray.component2() = this[1]
private operator fun DoubleArray.component3() = this[2]
private operator fun DoubleArray.component4() = this[3]
