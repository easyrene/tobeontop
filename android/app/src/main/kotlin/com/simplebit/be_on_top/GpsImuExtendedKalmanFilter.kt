package com.simplebit.be_on_top.location

import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Bewegungsprofile für [GPSImu3DFusionFilter] und den Service. Ein Profil bündelt alles, was von
 * der Aktivität abhängt: Rauschmodell, physikalische Obergrenzen und die Schwellen fürs Gating.
 */
enum class ActivityModel(
    /** Erwartete horizontale Beschleunigungsstreuung, m/s². */
    val accelerationNoiseMps2: Double,
    /** Erwartete vertikale Beschleunigungsstreuung, m/s². */
    val verticalAccelerationNoiseMps2: Double,
    /** Erwartete Streuung der GPS-Geschwindigkeit, m/s. */
    val speedNoiseMps: Double,
    /** Erwartete Streuung der GPS-Höhe, m. */
    val altitudeNoiseMeters: Double,
    /** Obergrenze der Vertikalgeschwindigkeit, m/s. */
    val maxVerticalSpeedMps: Double,
    /** Obergrenze der vertikalen IMU-Beschleunigung im Filter, m/s². */
    val maxVerticalAccelMps2: Double,
    /** Zeitkonstante, mit der die Vertikalgeschwindigkeit ohne Messung abklingt, s. */
    val verticalVelocityDecayTauS: Double,
    /** Kipprate des Geräts (rad/s), ab der die vertikale Beschleunigung kurz ignoriert wird. */
    val tiltRateThresholdRadS: Double,
    /** Ab dieser GPS-Geschwindigkeit (m/s) wird der Stillstandsdetektor (ZUPT) übergangen. */
    val zuptVetoSpeedMps: Double,
    /** Plausible Obergrenze für zurückgelegte Strecke zwischen zwei GPS-Fixes. */
    val maxTravelSpeedMps: Double
) {
    //              accH  accV  speed alt   maxVz maxAz tau  tilt  zupt
    HIKING(         1.2,  1.5,  1.5,  6.0,  2.5,  3.0,  3.0, 0.3,  0.7,  5.5),
    RUNNING(        2.0,  2.0,  1.5,  6.0,  3.0,  4.0,  3.0, 0.5,  1.0,  9.0),
    CYCLING(        2.0,  2.5,  1.0,  6.0,  4.0,  4.0,  5.0, 0.5,  1.0,  35.0),
    MOUNTAIN_BIKING(4.0,  5.0,  1.5,  8.0,  5.0,  6.0,  4.0, 0.8,  1.0,  25.0),
    CLIMBING(       1.5,  2.5,  2.0,  4.0,  3.0,  3.0,  3.0, 0.4,  0.5,  5.5)
}

/** Filterzustand im lokalen East-North-Up-System. */
data class Fusion3DState(
    val eastMeters: Double,
    val northMeters: Double,
    val upMeters: Double,
    val eastVelocityMps: Double,
    val northVelocityMps: Double,
    val upVelocityMps: Double,
    val yawRadians: Double
)

/** Ergebnis eines GPS-Updates, für Logging und Diagnose. */
sealed class GpsResult {
    data class Applied(val mahalanobis: Double, val softGated: Boolean) : GpsResult()
    data class Rejected(val mahalanobis: Double) : GpsResult()
    /** Mehrere Fixes in Folge verworfen: Filter wurde auf den GPS-Fix zurückgesetzt. */
    object Reanchored : GpsResult()
    object Ignored : GpsResult()
}

/**
 * GPS + IMU Extended Kalman Filter für Outdoor-Aktivitäten mit Höhe.
 *
 * Zustand x = [east, north, up, vEast, vNorth, vUp, yaw]
 * yaw: Kompass-Konvention (0 = Nord, im Uhrzeigersinn positiv), Bereich [-π, π].
 *
 * Alle Messungen sind direkte Messungen einzelner Zustandskomponenten mit diagonalem Rauschen.
 * Das vereinfacht die Updates: H wählt nur Zeilen aus.
 *
 * - [predict]: IMU-getrieben, Beschleunigungen müssen bereits im ENU-System vorliegen.
 *   Die vertikale Beschleunigung ist die schwächste Größe (Gravitationsrest bei Lageänderung)
 *   und wird deshalb mit Totband, Begrenzung und einer Dämpfung der Vertikalgeschwindigkeit
 *   behandelt, und kann vom Aufrufer als nicht vertrauenswürdig markiert werden.
 * - [updateGps]: Position (+ Geschwindigkeit) mit Mahalanobis-Gating, bei dauerhaften
 *   Ablehnungen Re-Anchor. Yaw aus GPS-Bearing und Höhe laufen als eigene Updates.
 * - Yaw-Korrekturen werden nur weich abgeschwächt, nie hart verworfen (kein Lock-out).
 */
class GPSImu3DFusionFilter(
    originLat: Double,
    originLon: Double,
    /** null = noch keine Höhe bekannt, der erste Höhenwert setzt sie. */
    initialAltitude: Double? = null,
    initialYaw: Double = 0.0,
    activityModel: ActivityModel = ActivityModel.HIKING,
    private val processNoiseYawRate: Double = 0.05,
    /** GPS-Fehler sind zeitlich korreliert, `accuracy` ist daher zu optimistisch. */
    private val gpsNoiseInflation: Double = 1.5,
    /** So viele verworfene Fixes in Folge führen zum Re-Anchor. */
    private val maxConsecutiveRejects: Int = 5,
    /** Schwache Prior-Annahme "vertikale Geschwindigkeit ≈ 0", bremst Drift der Höhe. */
    private val verticalVelocityStdMps: Double = 1.0
) {
    private companion object {
        const val N = 7
        const val EAST = 0
        const val NORTH = 1
        const val UP = 2
        const val V_EAST = 3
        const val V_NORTH = 4
        const val V_UP = 5
        const val YAW = 6

        // WGS-84
        const val A = 6378137.0
        const val E2 = 0.00669437999014

        // Mahalanobis-Schwellen (Wurzel der Chi²-Quantile 95 % / 99,9 %)
        const val SOFT_1D = 1.96
        const val HARD_1D = 3.29
        const val SOFT_2D = 2.45
        const val HARD_2D = 3.72
        const val SOFT_4D = 3.08
        const val HARD_4D = 4.30

        /** Ab hier ist die GPS-Bearing für einen Geschwindigkeitsvektor brauchbar. */
        const val MIN_SPEED_FOR_VELOCITY_MPS = 0.5
        /** Ab hier ist die GPS-Bearing für eine Yaw-Korrektur brauchbar. */
        const val MIN_SPEED_FOR_YAW_MPS = 1.0
        /** Rauschen der Nullgeschwindigkeits-Messung, wenn GPS "steht" meldet. */
        const val STANDSTILL_VELOCITY_STD_MPS = 0.5
        /** Vertikale Beschleunigung darunter gilt als Bias/Rauschen und wird auf 0 gesetzt, m/s². */
        const val ACCEL_UP_DEADBAND_MPS2 = 0.3

        fun wrapToPi(angle: Double): Double {
            var a = angle % (2 * Math.PI)
            if (a > Math.PI) a -= 2 * Math.PI
            if (a < -Math.PI) a += 2 * Math.PI
            return a
        }

        fun multiply(a: Array<DoubleArray>, b: Array<DoubleArray>): Array<DoubleArray> {
            val rows = a.size
            val inner = b.size
            val cols = b[0].size
            return Array(rows) { i ->
                DoubleArray(cols) { j ->
                    var s = 0.0
                    for (k in 0 until inner) s += a[i][k] * b[k][j]
                    s
                }
            }
        }

        fun transpose(a: Array<DoubleArray>): Array<DoubleArray> =
            Array(a[0].size) { j -> DoubleArray(a.size) { i -> a[i][j] } }

        /** Gauss-Jordan mit Pivotsuche. Null, wenn die Matrix singulär ist. */
        fun invert(m: Array<DoubleArray>): Array<DoubleArray>? {
            val n = m.size
            val a = Array(n) { i ->
                DoubleArray(2 * n) { j -> if (j < n) m[i][j] else if (j - n == i) 1.0 else 0.0 }
            }
            for (col in 0 until n) {
                var pivot = col
                for (row in col + 1 until n) {
                    if (abs(a[row][col]) > abs(a[pivot][col])) pivot = row
                }
                if (abs(a[pivot][col]) < 1e-12) return null
                val tmp = a[col]; a[col] = a[pivot]; a[pivot] = tmp
                val p = a[col][col]
                for (j in 0 until 2 * n) a[col][j] /= p
                for (row in 0 until n) {
                    if (row == col) continue
                    val f = a[row][col]
                    if (f == 0.0) continue
                    for (j in 0 until 2 * n) a[row][j] -= f * a[col][j]
                }
            }
            return Array(n) { i -> DoubleArray(n) { j -> a[i][n + j] } }
        }
    }

    // Meter pro Radiant am Ursprung (Meridian- und Primvertikalkrümmungsradius)
    private val originLatDeg = originLat
    private val originLonDeg = originLon
    private val metersPerRadNorth: Double
    private val metersPerRadEast: Double

    init {
        val lat = Math.toRadians(originLat)
        val s = sin(lat)
        val w2 = 1.0 - E2 * s * s
        val w = sqrt(w2)
        metersPerRadNorth = A * (1.0 - E2) / (w2 * w)
        metersPerRadEast = A * cos(lat) / w
    }

    private var model = activityModel
    private val x = doubleArrayOf(0.0, 0.0, initialAltitude ?: 0.0, 0.0, 0.0, 0.0, initialYaw)
    private val P = Array(N) { DoubleArray(N) }
    private var hasAltitude = initialAltitude != null
    private var lastAltitudeMeasurementNanos: Long? = null
    private var lastAltitudeEastMeters: Double? = null
    private var lastAltitudeNorthMeters: Double? = null
    private var consecutiveRejects = 0

    init {
        P[EAST][EAST] = 25.0
        P[NORTH][NORTH] = 25.0
        P[UP][UP] = if (hasAltitude) model.altitudeNoiseMeters * model.altitudeNoiseMeters else 1e6
        P[V_EAST][V_EAST] = 4.0
        P[V_NORTH][V_NORTH] = 4.0
        P[V_UP][V_UP] = verticalVelocityStdMps * verticalVelocityStdMps
        P[YAW][YAW] = 10.0
    }

    var activityModel: ActivityModel
        get() = model
        set(value) { model = value }

    val currentState: Fusion3DState
        get() = Fusion3DState(x[EAST], x[NORTH], x[UP], x[V_EAST], x[V_NORTH], x[V_UP], x[YAW])

    val yaw: Double get() = x[YAW]

    /** Horizontale Bodengeschwindigkeit in m/s (wie die GPS-Speed). */
    val speed: Double get() = sqrt(x[V_EAST] * x[V_EAST] + x[V_NORTH] * x[V_NORTH])

    /** Radiale 1-Sigma-Positionsunsicherheit in Metern. */
    val horizontalAccuracyMeters: Double
        get() = sqrt(max(P[EAST][EAST], 0.0) + max(P[NORTH][NORTH], 0.0))

    fun currentLatLon(): Pair<Double, Double> = Pair(
        originLatDeg + Math.toDegrees(x[NORTH] / metersPerRadNorth),
        originLonDeg + Math.toDegrees(x[EAST] / metersPerRadEast)
    )

    // ---- Predict ----------------------------------------------------------

    /**
     * IMU-Prädiktion.
     * @param accelEast, accelNorth, accelUp lineare Beschleunigung im ENU-System, m/s²
     * @param yawRate Drehrate um die Hochachse in rad/s, **im Uhrzeigersinn positiv**
     *   (Kompass-Konvention). Das Gyro liefert sie mathematisch positiv, also umkehren.
     * @param dt Zeit seit dem letzten Aufruf in Sekunden
     * @param verticalAccelTrusted false, wenn [accelUp] gerade unzuverlässig ist (z. B. kurz nach
     *   einer Kippbewegung des Geräts, wenn die Gravitationsschätzung des Sensors nachhinkt).
     *   Die vertikale Beschleunigung wird dann als 0 angenommen.
     */
    fun predict(
        accelEast: Double,
        accelNorth: Double,
        accelUp: Double,
        yawRate: Double,
        dt: Double,
        verticalAccelTrusted: Boolean = true
    ) {
        if (!(dt > 0.0) || !dt.isFinite()) return
        if (!accelEast.isFinite() || !accelNorth.isFinite() || !accelUp.isFinite() || !yawRate.isFinite()) return

        // Vertikale Beschleunigung: nur wenn vertrauenswürdig, mit Totband und Begrenzung
        val aUp = if (verticalAccelTrusted && abs(accelUp) > ACCEL_UP_DEADBAND_MPS2)
            accelUp.coerceIn(-model.maxVerticalAccelMps2, model.maxVerticalAccelMps2) else 0.0

        x[EAST] += x[V_EAST] * dt + 0.5 * accelEast * dt * dt
        x[NORTH] += x[V_NORTH] * dt + 0.5 * accelNorth * dt * dt
        x[UP] += x[V_UP] * dt + 0.5 * aUp * dt * dt
        x[V_EAST] += accelEast * dt
        x[V_NORTH] += accelNorth * dt
        x[V_UP] += aUp * dt
        x[YAW] = wrapToPi(x[YAW] + yawRate * dt)

        // P = F P Fᵀ + Q, F = I + dt auf (Position ← Geschwindigkeit). In place, ohne Allokation.
        for (k in 0..2) for (j in 0 until N) P[k][j] += dt * P[k + 3][j]
        for (k in 0..2) for (i in 0 until N) P[i][k] += dt * P[i][k + 3]

        // Vertikalgeschwindigkeit laufend dämpfen und begrenzen: Ein Fehler in aUp bleibt so nicht
        // stehen, sondern klingt ab. Die Kovarianz wird passend skaliert (v' = decay · v).
        val decay = exp(-dt / model.verticalVelocityDecayTauS)
        x[V_UP] = (x[V_UP] * decay).coerceIn(-model.maxVerticalSpeedMps, model.maxVerticalSpeedMps)
        for (j in 0 until N) P[V_UP][j] *= decay
        for (i in 0 until N) P[i][V_UP] *= decay

        val qh = model.accelerationNoiseMps2 * model.accelerationNoiseMps2
        val qv = model.verticalAccelerationNoiseMps2 * model.verticalAccelerationNoiseMps2
        addAxisNoise(EAST, V_EAST, qh, dt)
        addAxisNoise(NORTH, V_NORTH, qh, dt)
        addAxisNoise(UP, V_UP, qv, dt)
        P[YAW][YAW] += processNoiseYawRate * processNoiseYawRate * dt * dt
        boundVariance(EAST, 2500.0)
        boundVariance(NORTH, 2500.0)
        boundVariance(UP, 2500.0)
        boundVariance(V_EAST, 100.0)
        boundVariance(V_NORTH, 100.0)
        boundVariance(V_UP, 100.0)
        boundVariance(YAW, Math.PI * Math.PI)
    }

    /** Caps a diagonal while preserving covariance symmetry and positive semidefiniteness. */
    private fun boundVariance(index: Int, maximum: Double) {
        val variance = P[index][index]
        if (!variance.isFinite() || variance <= maximum) return
        val scale = sqrt(maximum / variance)
        for (i in 0 until N) {
            P[index][i] *= scale
            P[i][index] *= scale
        }
    }

    /** Diskretisiertes Rauschmodell "weiße Beschleunigung" für ein (Position, Geschwindigkeit)-Paar. */
    private fun addAxisNoise(p: Int, v: Int, q: Double, dt: Double) {
        val dt2 = dt * dt
        P[p][p] += q * dt2 * dt2 / 4.0
        P[p][v] += q * dt2 * dt / 2.0
        P[v][p] += q * dt2 * dt / 2.0
        P[v][v] += q * dt2
    }

    // ---- GPS --------------------------------------------------------------

    /**
     * Fusioniert einen GPS-Fix. Die Höhe ist optional, manche Provider liefern sie nicht.
     * Verworfene Fixes ändern den Zustand nicht, außer nach [maxConsecutiveRejects] in Folge.
     */
    fun updateGps(
        lat: Double,
        lon: Double,
        altitudeMeters: Double?,
        gpsSpeedMps: Double? = null,
        gpsBearingRad: Double? = null,
        horizontalAccuracyMeters: Double = 5.0,
        verticalAccuracyMeters: Double = model.altitudeNoiseMeters,
        timestampNanos: Long = System.nanoTime()
    ): GpsResult {
        if (!lat.isFinite() || !lon.isFinite() ||
            !horizontalAccuracyMeters.isFinite() || horizontalAccuracyMeters <= 0.0
        ) return GpsResult.Ignored

        val east = Math.toRadians(lon - originLonDeg) * metersPerRadEast
        val north = Math.toRadians(lat - originLatDeg) * metersPerRadNorth
        val posStd = horizontalAccuracyMeters * gpsNoiseInflation
        val posVar = posStd * posStd

        // Geschwindigkeitsmessung: Vektor aus Speed/Bearing, oder "steht" bei Speed ≈ 0
        val speed = gpsSpeedMps?.takeIf { it.isFinite() && it >= 0.0 }
        var velEast = 0.0
        var velNorth = 0.0
        var velVar = 0.0
        var hasVelocity = false
        if (speed != null && gpsBearingRad != null && gpsBearingRad.isFinite() &&
            speed >= MIN_SPEED_FOR_VELOCITY_MPS
        ) {
            velEast = speed * sin(gpsBearingRad)
            velNorth = speed * cos(gpsBearingRad)
            velVar = model.speedNoiseMps * model.speedNoiseMps
            hasVelocity = true
        } else if (speed != null && speed < MIN_SPEED_FOR_VELOCITY_MPS) {
            velVar = STANDSTILL_VELOCITY_STD_MPS * STANDSTILL_VELOCITY_STD_MPS
            hasVelocity = true
        }

        val rows = if (hasVelocity) intArrayOf(EAST, NORTH, V_EAST, V_NORTH) else intArrayOf(EAST, NORTH)
        val z = if (hasVelocity) doubleArrayOf(east, north, velEast, velNorth) else doubleArrayOf(east, north)
        val r = if (hasVelocity) doubleArrayOf(posVar, posVar, velVar, velVar) else doubleArrayOf(posVar, posVar)
        val y = DoubleArray(rows.size) { z[it] - x[rows[it]] }

        val hard = if (hasVelocity) HARD_4D else HARD_2D
        val soft = if (hasVelocity) SOFT_4D else SOFT_2D
        val d = mahalanobis(rows, y, r)

        if (d > hard) {
            consecutiveRejects++
            if (consecutiveRejects >= maxConsecutiveRejects) {
                reanchor(east, north, posVar, velEast, velNorth, if (hasVelocity) velVar else 4.0)
                return GpsResult.Reanchored
            }
            return GpsResult.Rejected(d)
        }
        consecutiveRejects = 0

        val softGated = d > soft
        if (softGated) inflate(r, d, soft)
        correct(rows, y, r)

        if (speed != null && gpsBearingRad != null) correctYawWithBearing(gpsBearingRad, speed)
        applyVerticalVelocityPrior()
        if (altitudeMeters != null) {
            updateAltitude(
                altitudeMeters,
                verticalAccuracyMeters,
                timestampNanos,
                east,
                north
            )
        }

        return GpsResult.Applied(d, softGated)
    }

    /** Setzt Position und Geschwindigkeit auf den GPS-Fix zurück (Filter war offenbar abgedriftet). */
    private fun reanchor(
        east: Double, north: Double, posVar: Double,
        velEast: Double, velNorth: Double, velVar: Double
    ) {
        x[EAST] = east
        x[NORTH] = north
        x[V_EAST] = velEast
        x[V_NORTH] = velNorth
        resetVariable(EAST, posVar)
        resetVariable(NORTH, posVar)
        resetVariable(V_EAST, velVar)
        resetVariable(V_NORTH, velVar)
        consecutiveRejects = 0
    }

    // ---- Höhe -------------------------------------------------------------

    /**
     * Absolute Höhenmessung als eigenes 1-DOF-Update, unabhängig von der horizontalen Korrektur.
     * Taugt auch für andere Quellen, z. B. eine SRTM-Höhe (Rauschen 3 bis 5 m). Alle Quellen
     * müssen im selben Höhenbezug liegen (Meereshöhe oder Ellipsoid, nicht gemischt).
     *
     * Höhenänderungen oberhalb der aktivitätsabhängigen Vertikalgeschwindigkeit werden verworfen.
     */
    fun updateAltitude(
        altitudeMeters: Double,
        noiseStdDevMeters: Double = model.altitudeNoiseMeters,
        timestampNanos: Long = System.nanoTime(),
        eastMeters: Double? = null,
        northMeters: Double? = null
    ) {
        if (!altitudeMeters.isFinite() || !noiseStdDevMeters.isFinite() || noiseStdDevMeters <= 0.0) return
        val variance = noiseStdDevMeters * noiseStdDevMeters

        if (!hasAltitude) {
            hasAltitude = true
            x[UP] = altitudeMeters
            resetVariable(UP, variance)
            lastAltitudeMeasurementNanos = timestampNanos
            lastAltitudeEastMeters = eastMeters
            lastAltitudeNorthMeters = northMeters
            return
        }

        val lastMeasurementNanos = lastAltitudeMeasurementNanos
        val elapsedSeconds = if (
            lastMeasurementNanos == null || timestampNanos <= lastMeasurementNanos
        ) {
            0.0
        } else {
            (timestampNanos - lastMeasurementNanos) / 1_000_000_000.0
        }
        val timeAllowance = model.maxVerticalSpeedMps * elapsedSeconds.coerceAtMost(10.0)
        val noiseAllowance = max(12.0, 3.0 * noiseStdDevMeters)
        val horizontalDistance = if (
            eastMeters != null && northMeters != null &&
            lastAltitudeEastMeters != null && lastAltitudeNorthMeters != null
        ) {
            val eastDelta = eastMeters - lastAltitudeEastMeters!!
            val northDelta = northMeters - lastAltitudeNorthMeters!!
            sqrt(eastDelta * eastDelta + northDelta * northDelta)
        } else {
            0.0
        }
        val allowedChange = timeAllowance + horizontalDistance * 2.0 + noiseAllowance
        if (abs(altitudeMeters - x[UP]) > allowedChange) return

        lastAltitudeMeasurementNanos = timestampNanos
        lastAltitudeEastMeters = eastMeters
        lastAltitudeNorthMeters = northMeters
        val rows = intArrayOf(UP)
        val y = doubleArrayOf(altitudeMeters - x[UP])
        val r = doubleArrayOf(variance)
        val d = mahalanobis(rows, y, r)

        if (d > SOFT_1D) inflate(r, d, SOFT_1D)
        correct(rows, y, r)
    }

    private fun applyVerticalVelocityPrior() {
        correct(
            intArrayOf(V_UP),
            doubleArrayOf(-x[V_UP]),
            doubleArrayOf(verticalVelocityStdMps * verticalVelocityStdMps)
        )
    }

    // ---- Stillstand und Yaw ----------------------------------------------

    /**
     * Zero-Velocity-Update: verhindert Drift durch Accel-Rauschen im Stillstand.
     * [predict] soll weiterhin unabhängig davon aufgerufen werden.
     */
    fun applyZeroVelocityUpdate(noiseStdDevMps: Double = 0.05) {
        val rows = intArrayOf(V_EAST, V_NORTH, V_UP)
        val v = noiseStdDevMps * noiseStdDevMps
        correct(rows, DoubleArray(3) { -x[rows[it]] }, doubleArrayOf(v, v, v))
    }

    /** Yaw aus dem lagekompensierten Geräte-Azimut (muss auf geografisch Nord bezogen sein). */
    fun correctYawWithDeviceOrientation(
        azimuthRad: Double,
        noiseStdDevRad: Double = Math.toRadians(10.0)
    ) {
        if (!azimuthRad.isFinite()) return
        correctYaw(azimuthRad, noiseStdDevRad)
    }

    /** Yaw aus der GPS-Bewegungsrichtung. Nur bei genug Tempo sinnvoll, das Rauschen skaliert mit ihm. */
    fun correctYawWithBearing(bearingRad: Double, speedMps: Double) {
        if (!bearingRad.isFinite() || speedMps < MIN_SPEED_FOR_YAW_MPS) return
        val noiseDeg = when {
            speedMps < 2.0 -> 25.0
            speedMps < 3.0 -> 15.0
            else -> 8.0
        }
        correctYaw(bearingRad, Math.toRadians(noiseDeg))
    }

    /**
     * Yaw-Update mit Winkel-Wraparound. Nur weiche Abschwächung, kein hartes Verwerfen:
     * Sonst könnte ein einmal falsches Yaw (z. B. nach Gyro-Drift) nie mehr korrigiert werden.
     */
    private fun correctYaw(target: Double, noiseStdDevRad: Double) {
        val rows = intArrayOf(YAW)
        val y = doubleArrayOf(wrapToPi(target - x[YAW]))
        val r = doubleArrayOf(noiseStdDevRad * noiseStdDevRad)
        val d = mahalanobis(rows, y, r)
        if (d > SOFT_1D) inflate(r, d, SOFT_1D)
        correct(rows, y, r)
    }

    // ---- Kalman-Kern ------------------------------------------------------

    private fun innovationCovariance(rows: IntArray, r: DoubleArray): Array<DoubleArray> =
        Array(rows.size) { a ->
            DoubleArray(rows.size) { b -> P[rows[a]][rows[b]] + if (a == b) r[a] else 0.0 }
        }

    /** sqrt(yᵀ S⁻¹ y), unendlich bei singulärem S. */
    private fun mahalanobis(rows: IntArray, y: DoubleArray, r: DoubleArray): Double {
        val sInv = invert(innovationCovariance(rows, r)) ?: return Double.POSITIVE_INFINITY
        var d2 = 0.0
        for (i in y.indices) for (j in y.indices) d2 += y[i] * sInv[i][j] * y[j]
        return sqrt(max(d2, 0.0))
    }

    /** Weiche Abschwächung: Messrauschen wächst quadratisch mit der Überschreitung der Schwelle. */
    private fun inflate(r: DoubleArray, distance: Double, softStart: Double) {
        val over = distance - softStart
        val factor = 1.0 + over * over
        for (i in r.indices) r[i] *= factor
    }

    /**
     * Kalman-Update für direkte Messungen der Komponenten [rows] mit diagonalem Rauschen [r].
     * Kovarianz in Joseph-Form (bleibt symmetrisch und positiv definit).
     * @return false, wenn S singulär war (dann bleibt alles unverändert)
     */
    private fun correct(rows: IntArray, y: DoubleArray, r: DoubleArray): Boolean {
        val m = rows.size
        val sInv = invert(innovationCovariance(rows, r)) ?: return false

        // K = P Hᵀ S⁻¹ (N x m)
        val k = Array(N) { i ->
            DoubleArray(m) { c ->
                var s = 0.0
                for (b in 0 until m) s += P[i][rows[b]] * sInv[b][c]
                s
            }
        }
        for (i in 0 until N) {
            var s = 0.0
            for (c in 0 until m) s += k[i][c] * y[c]
            x[i] += s
        }

        // P = (I − K H) P (I − K H)ᵀ + K R Kᵀ
        val a = Array(N) { i -> DoubleArray(N) { j -> if (i == j) 1.0 else 0.0 } }
        for (i in 0 until N) for (c in 0 until m) a[i][rows[c]] -= k[i][c]
        val joseph = multiply(multiply(a, P), transpose(a))
        for (i in 0 until N) for (j in 0 until N) {
            var kr = 0.0
            for (c in 0 until m) kr += k[i][c] * r[c] * k[j][c]
            P[i][j] = joseph[i][j] + kr
        }
        symmetrize()
        x[YAW] = wrapToPi(x[YAW])
        return true
    }

    private fun symmetrize() {
        for (i in 0 until N) {
            for (j in i + 1 until N) {
                val avg = 0.5 * (P[i][j] + P[j][i])
                P[i][j] = avg
                P[j][i] = avg
            }
            if (P[i][i] < 1e-9) P[i][i] = 1e-9
        }
    }

    /** Setzt die Varianz einer Komponente und entkoppelt sie von allen anderen. */
    private fun resetVariable(i: Int, variance: Double) {
        for (j in 0 until N) {
            P[i][j] = 0.0
            P[j][i] = 0.0
        }
        P[i][i] = variance
    }
}