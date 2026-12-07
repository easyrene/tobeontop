package com.simplebit.be_on_top

import android.util.Log
import kotlin.math.acos
import kotlin.math.sqrt

/**
 * Detects whether the device is stationary or moving, based on a sliding
 * window of linear-acceleration, gyroscope, and (optionally) rotation-matrix
 * samples.
 *
 * Usage:
 *   val detector = StationaryDetector()
 *   // on every accelerometer sample (linear acceleration, gravity removed):
 *   detector.addAccelSample(ax, ay, az, timestampNanos)
 *   // on every gyroscope sample:
 *   detector.addGyroSample(gx, gy, gz, timestampNanos)
 *   // on every SensorManager.getRotationMatrix() output (9-element array):
 *   detector.addRotationMatrixSample(rotationMatrix, timestampNanos)
 *   // on every azimuth value (radians), e.g. from SensorManager.getOrientation()[0]:
 *   detector.addAzimuthSample(azimuthRad, timestampNanos)
 *
 *   if (detector.isStationary) {
 *       // throttle / suppress GPS updates, freeze Kalman filter velocity state, etc.
 *   }
 *
 * The detector uses variance over a sliding time window rather than raw
 * instantaneous samples, because single accelerometer/gyro/rotation readings
 * are far too noisy to threshold directly. Hysteresis (two different
 * thresholds for entering vs. leaving the "stationary" state) prevents rapid
 * flapping between states when values sit near the boundary.
 *
 * The rotation-matrix signal is complementary to the gyroscope, not a
 * replacement: it is derived independently (typically from the fused
 * rotation-vector sensor) and catches slow orientation drift that a raw
 * gyroscope integration might miss, while the gyroscope reacts faster to
 * sudden rotation.
 */
class StationaryDetector(
    // Window length over which variance is computed.
    private val windowMillis: Long = 1000L,

    // Thresholds for linear-acceleration magnitude variance (m/s^2)^2.
    // Typical stationary noise floor for phone "linear acceleration" output
    // is roughly 0.01-0.05 m/s^2, so variance thresholds are set well below
    // the level produced by genuine walking/vehicle motion.
    private val accelVarianceEnterStationary: Double = 0.0008,   // below this -> considered still
    private val accelVarianceExitStationary: Double = 0.0025,    // above this -> considered moving

    // Thresholds for gyroscope magnitude variance (rad/s)^2.
    // Guards against cases where the phone is picked up/rotated without
    // translating, which pure accelerometer variance can miss or misread.
    private val gyroVarianceEnterStationary: Double = 0.0006,
    private val gyroVarianceExitStationary: Double = 0.0020,

    // Thresholds for the rotation-matrix delta-angle variance (radians^2).
    // The delta angle is the rotation between two consecutive rotation
    // matrices, so its variance behaves like an angular-velocity variance
    // and uses a similarly small scale to the gyroscope thresholds.
    private val rotationVarianceEnterStationary: Double = 0.0006,
    private val rotationVarianceExitStationary: Double = 0.0020,

    // Thresholds for the azimuth delta-angle variance (radians^2). Azimuth
    // only captures rotation about the vertical axis (compass heading), so
    // it is a weaker, complementary signal, not a substitute for the full
    // rotation-matrix delta angle above.
    private val azimuthVarianceEnterStationary: Double = 0.0006,
    private val azimuthVarianceExitStationary: Double = 0.0020,

    // Minimum number of samples required in the window before making a
    // decision, to avoid acting on too little data right after start-up.
    private val minSamplesInWindow: Int = 8
) {

    private data class Sample(val magnitude: Double, val timestampNanos: Long)

    private val accelWindow = ArrayDeque<Sample>()
    private val gyroWindow = ArrayDeque<Sample>()
    private val rotationWindow = ArrayDeque<Sample>()
    private val azimuthWindow = ArrayDeque<Sample>()

    // Last rotation matrix seen, needed to compute the delta angle to the
    // next one. Null until the first sample arrives.
    private var lastRotationMatrix: FloatArray? = null

    // Last azimuth seen (radians), needed to compute the wrapped delta to
    // the next one. Null until the first sample arrives.
    private var lastAzimuthRad: Double? = null

    /** Current stationary state. Starts as "moving" until proven otherwise. */
    var isStationary: Boolean = true
        private set

    /** Call this whenever a new linear-acceleration sample arrives. */
    fun addAccelSample(ax: Float, ay: Float, az: Float, timestampNanos: Long) {
        val magnitude = sqrt((ax * ax + ay * ay + az * az).toDouble())
        pushAndTrim(accelWindow, Sample(magnitude, timestampNanos), timestampNanos)
        //Log.d("StationaryDetector", "accelWindow.size=${accelWindow.size}")
        evaluate(timestampNanos)
    }

    /** Call this whenever a new gyroscope sample arrives. */
    fun addRotationVectorSample(gx: Float, gy: Float, gz: Float, timestampNanos: Long) {
        val magnitude = sqrt((gx * gx + gy * gy + gz * gz).toDouble())
        pushAndTrim(gyroWindow, Sample(magnitude, timestampNanos), timestampNanos)
        //Log.d("StationaryDetector", "accelWindow.size=${gyroWindow.size}")
        evaluate(timestampNanos)
    }

    /**
     * Call this whenever a new rotation matrix arrives, e.g. from
     * SensorManager.getRotationMatrix(matrix, ...) fed by the rotation-vector
     * sensor. Expects the standard flat 9-element row-major array:
     * [R0 R1 R2 R3 R4 R5 R6 R7 R8].
     *
     * Internally this computes the angle between the previous and current
     * orientation and feeds that angle into its own sliding-window variance,
     * the same way addGyroSample() does for raw angular velocity.
     */
    fun addRotationMatrixSample(rotationMatrix: FloatArray, timestampNanos: Long) {
        require(rotationMatrix.size == 9) { "Expected a 9-element rotation matrix" }

        val previous = lastRotationMatrix
        lastRotationMatrix = rotationMatrix.copyOf()

        if (previous == null) {
            // Nothing to compare against yet; wait for the next sample.
            return
        }

        val deltaAngle = angleBetweenRotationMatrices(previous, rotationMatrix)
        pushAndTrim(rotationWindow, Sample(deltaAngle, timestampNanos), timestampNanos)
        evaluate(timestampNanos)
    }

    /**
     * Computes the rotation angle (radians) between two rotation matrices via
     * R_delta = R1^T * R2, then angle = arccos((trace(R_delta) - 1) / 2).
     * Only the trace of the product is needed, so it is computed directly
     * without building the full 3x3 product matrix.
     */
    private fun angleBetweenRotationMatrices(r1: FloatArray, r2: FloatArray): Double {
        // trace(R1^T * R2) = sum over i,j of R1[j*3+i] * R2[j*3+i]
        // (since (R1^T * R2)[i][i] = sum_j R1[j][i] * R2[j][i])
        var trace = 0.0
        for (i in 0 until 9) {
            trace += r1[i].toDouble() * r2[i].toDouble()
        }
        // Clamp for numerical safety before acos.
        val cosAngle = ((trace - 1.0) / 2.0).coerceIn(-1.0, 1.0)
        return acos(cosAngle)
    }

    /**
     * Call this whenever a new azimuth value arrives, e.g.
     * SensorManager.getOrientation(rotationMatrix, out)[0]. Expects radians
     * in the standard [-PI, PI] range that getOrientation() returns.
     *
     * Only captures rotation about the vertical axis (compass heading), so
     * this is a cheap additional signal since the azimuth is already being
     * computed elsewhere, not a replacement for addRotationMatrixSample(),
     * which also catches pitch/roll changes (e.g. picking the phone up).
     *
     * The raw azimuth wraps around at +-PI (e.g. 3.14 -> -3.14 for a tiny
     * real rotation), so the delta to the previous sample is unwrapped into
     * the shortest angular distance before being fed into the sliding
     * window, to avoid spurious variance spikes at the wrap boundary.
     */
    fun addAzimuthSample(azimuthRad: Double, timestampNanos: Long) {
        val previous = lastAzimuthRad
        lastAzimuthRad = azimuthRad

        if (previous == null) {
            // Nothing to compare against yet; wait for the next sample.
            return
        }

        val delta = shortestAngleDelta(previous, azimuthRad)
        pushAndTrim(azimuthWindow, Sample(delta, timestampNanos), timestampNanos)
        evaluate(timestampNanos)
    }

    /**
     * Wraps an angle difference (radians) into the shortest signed distance
     * in [-PI, PI], so a jump across the +-PI boundary (e.g. 3.14 -> -3.14)
     * is correctly treated as a tiny rotation rather than a ~2*PI jump.
     */
    private fun shortestAngleDelta(fromRad: Double, toRad: Double): Double {
        var delta = toRad - fromRad
        while (delta > Math.PI) delta -= 2.0 * Math.PI
        while (delta < -Math.PI) delta += 2.0 * Math.PI
        return delta
    }

    private fun pushAndTrim(window: ArrayDeque<Sample>, sample: Sample, nowNanos: Long) {
        window.addLast(sample)
        val cutoffNanos = nowNanos - windowMillis * 1_000_000L
        while (window.isNotEmpty() && window.first().timestampNanos < cutoffNanos) {
            window.removeFirst()
        }
    }

    private fun variance(window: ArrayDeque<Sample>): Double? {
        if (window.size < minSamplesInWindow) return null
        val mean = window.sumOf { it.magnitude } / window.size
        return window.sumOf { (it.magnitude - mean) * (it.magnitude - mean) } / window.size
    }

    private fun evaluate(nowNanos: Long) {
        val accelVar = variance(accelWindow) ?: return
        val gyroVar = variance(gyroWindow) // null if no gyro samples yet; treated as "ignore"
        val rotationVar = variance(rotationWindow) // null if no rotation-matrix samples yet; treated as "ignore"
        val azimuthVar = variance(azimuthWindow) // null if no azimuth samples yet; treated as "ignore"

        //Log.d("StationaryDetector", "accel=$accelVar gyro=$gyroVar rotation=$rotationVar azimuth=$azimuthVar isStationary=$isStationary")

        if (isStationary) {
            // Currently stationary: ANY signal exceeding its higher "exit"
            // threshold is enough to declare motion, to avoid false negatives
            // (missing real movement is worse here than a slightly late exit).
            val accelSaysMoving = accelVar > accelVarianceExitStationary
            val gyroSaysMoving = gyroVar != null && gyroVar > gyroVarianceExitStationary
            val rotationSaysMoving = rotationVar != null && rotationVar > rotationVarianceExitStationary
            val azimuthSaysMoving = azimuthVar != null && azimuthVar > azimuthVarianceExitStationary
            if (accelSaysMoving || gyroSaysMoving || rotationSaysMoving || azimuthSaysMoving) {
                isStationary = false
            }
        } else {
            // Currently moving: ALL available signals must drop below their
            // lower "enter" threshold before declaring stationary, so a still
            // accelerometer during a slow rotation does not trigger a false
            // stationary state.
            val accelSaysStill = accelVar < accelVarianceEnterStationary
            val gyroSaysStill = gyroVar == null || gyroVar < gyroVarianceEnterStationary
            val rotationSaysStill = rotationVar == null || rotationVar < rotationVarianceEnterStationary
            val azimuthSaysStill = azimuthVar == null || azimuthVar < azimuthVarianceEnterStationary
            if (accelSaysStill && gyroSaysStill && rotationSaysStill && azimuthSaysStill) {
                isStationary = true
            }
        }
    }
}