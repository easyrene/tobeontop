package com.simplebit.be_on_top

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.hardware.GeomagneticField
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.location.Location
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import androidx.annotation.RequiresApi
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import com.google.android.gms.location.FusedLocationProviderClient
import com.google.android.gms.location.LocationCallback
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import com.simplebit.be_on_top.location.ActivityModel
import com.simplebit.be_on_top.location.GPSImu3DFusionFilter
import com.simplebit.be_on_top.location.GpsResult
import com.simplebit.be_on_top.location.LatLon
import com.simplebit.be_on_top.location.TrailSnapper
import java.util.ArrayDeque
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Foreground-Service: fusioniert GPS und IMU über einen Extended Kalman Filter
 * ([GPSImu3DFusionFilter]) und liefert das Ergebnis über [FusionUpdateListener] an Flutter.
 *
 * - GPS-Fixes laufen über [processLocation] (Gating und Re-Anchor stecken im Filter).
 * - Die IMU (linear acceleration, gyro) treibt `predict`; die Rotation-Vector-Orientierung
 *   liefert Heading und Lage und korrigiert bei langsamer Fahrt das Yaw.
 * - Die vertikale Beschleunigung wird nach Kippbewegungen kurz ignoriert: Die Gravitations-
 *   schätzung des Linear-Acceleration-Sensors hinkt dann hinterher und erzeugt eine
 *   Scheinbeschleunigung, die sonst als Höhensprung im Filter landet.
 * - Ist kein Listener gesetzt (App im Hintergrund), werden nur GPS-Updates gepuffert.
 * - Optional: [referenceTrail] aktiviert weiches Snapping der Kartendarstellung
 *   (beeinflusst den Filter nicht).
 * - Debug: [startMock] spielt GPX-Punkte durch denselben GPS-Pfad wie echtes GPS.
 */
@RequiresApi(Build.VERSION_CODES.CUPCAKE)
class GPSFusionForegroundServiceEnergySaver : Service(), SensorEventListener {

    companion object {
        private const val TAG = "GPSFusion"
        private const val CHANNEL_ID = "gps_fusion_channel"
        private const val NOTIFICATION_ID = 1001
        private const val MAX_PENDING = 20_000
        private const val NOTIFY_INTERVAL_MS = 1000L
        private const val HEADING_PUBLISH_INTERVAL_NS = 100_000_000L
        private val HEADING_PUBLISH_MIN_DELTA_RAD = Math.toRadians(1.0)
        private const val MAX_GPS_ACCURACY_METERS = 50f
        private const val GPS_RECOVERY_GAP_NS = 3_000_000_000L
        private const val MAX_GPS_ACCURACY_ALLOWANCE_METERS = 20.0
        private const val STATIONARY_GPS_CONFIRMATION_AGE_NS = 3_000_000_000L

        /** So lange nach der letzten Kippbewegung wird die vertikale Beschleunigung ignoriert. */
        private const val VERTICAL_TRUST_DELAY_NS = 1_000_000_000L

        // Ein gemeinsamer Lock für ID-Zähler und Puffer
        private val lock = Any()
        private var nextFusionUpdateId = 0L
        private val pendingFusionUpdates = ArrayDeque<Map<String, Any?>>()

        /** Von der Flutter-Bridge zu setzen. */
        @Volatile var listener: FusionUpdateListener? = null

        /** Referenzlinie fürs Trail-Snapping, null = kein Snapping. */
        @Volatile var referenceTrail: List<LatLon>? = null

        /** Nur für den Debug-Mock, wird in [onCreate] gesetzt. */
        @Volatile var instance: GPSFusionForegroundServiceEnergySaver? = null

        fun getPendingFusionUpdates(): List<Map<String, Any?>> =
            synchronized(lock) { pendingFusionUpdates.toList() }

        fun acknowledgePendingFusionUpdates(upToId: Long) {
            synchronized(lock) {
                while (true) {
                    val first = pendingFusionUpdates.peekFirst() ?: break
                    if ((first["id"] as Long) > upToId) break
                    pendingFusionUpdates.pollFirst()
                }
            }
        }

        fun acknowledgeAllPendingFusionUpdates() =
            synchronized(lock) { pendingFusionUpdates.clear() }
    }

    interface FusionUpdateListener {
        fun onFusionUpdate(
            id: Long,
            lat: Double,
            lon: Double,
            timestampMs: Long,
            speedMps: Double,
            yawRadians: Double,
            horizontalAccuracyMeters: Float,
            altitudeMeters: Double?,
            heading: Float,
            originalGpsLatitude: Double?,
            originalGpsLongitude: Double?,
            originalGpsSpeedMps: Float?,
            originalGpsBearingRadians: Double?,
            originalGpsAccuracyMeters: Float?,
            originalGpsAltitudeMeters: Double?,
            gpsMeasurementElapsedMs: Long?,
            gpsReplayRunId: Long?,
            isGpsUpdate: Boolean,
            altitudeEpoch: Int,
            isMock: Boolean
        )

        /** Nur relevant, wenn [referenceTrail] gesetzt ist. */
        fun onSnappedPositionUpdate(lat: Double, lon: Double) {}
    }

    private val isDebuggable: Boolean get() = (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
    private lateinit var fusedLocationClient: FusedLocationProviderClient
    private lateinit var sensorManager: SensorManager
    private lateinit var movementDetector: MovementDetector
    private val stationaryDetector = StationaryDetector()

    private var linearAccelerometer: Sensor? = null
    private var gyroscope: Sensor? = null
    private var rotationVectorSensor: Sensor? = null
    private var gravitySensor: Sensor? = null
    private var motionSensor: Sensor? = null
    private var stepSensor: Sensor? = null

    private var fusionFilter: GPSImu3DFusionFilter? = null
    private var activityModel = ActivityModel.HIKING
    private var mockActivityModel: ActivityModel? = null
    private val trackingModel get() = mockActivityModel ?: activityModel
    private var altitudeEpoch = 0
    private var energySaving = false

    // GPS
    private var locationCallback: LocationCallback? = null
    private var locationRequest: LocationRequest? = null
    private var locationUpdatesActive = false
    private var lastFix: Location? = null
    private var recoveryCandidate: Location? = null
    private var latestGpsSpeedMps = 0.0
    /** Magnetische Deklination: Rotation-Vector zeigt nach magnetisch Nord, GPS nach geografisch Nord. */
    private var declinationRad = 0.0
    /**
     * Höhenbezug für die ganze Sitzung, beim ersten Fix festgelegt: Meereshöhe (API 34+, falls
     * verfügbar) oder Ellipsoidhöhe. Würde der Bezug mittendrin wechseln, gäbe es einen Sprung
     * von rund 45 m.
     */
    private var useMslAltitude = false

    // IMU
    private var lastImuTimestampNs = 0L
    private var latestYawRate = 0.0
    private var lastTiltTimestampNs = 0L
    private val rotationMatrix = FloatArray(9)
    private val orientationAngles = FloatArray(3)
    private var hasOrientation = false
    private var lastDeviceAzimuthRad = Double.NaN
    private var lastPublishedHeadingRad = Double.NaN
    private var lastHeadingPublishNs = 0L

    // Sensors
    private var steps = 0L
    private var inMotion = false

    // Ausgabe
    private var lastPublishedTimeMs = 0L
    private var lastNotifyMs = 0L

    // Debug-Mock
    private val mockHandler = Handler(Looper.getMainLooper())
    @Volatile private var mockRunning = false
    private var mockRunId = 0L
    private var mockOnDone: (() -> Unit)? = null

    // ---- Lebenszyklus -----------------------------------------------------

    override fun onCreate() {
        super.onCreate()
        instance = this
        fusedLocationClient = LocationServices.getFusedLocationProviderClient(this)
        sensorManager = getSystemService(Context.SENSOR_SERVICE) as SensorManager
        linearAccelerometer = sensorManager.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION)
        gyroscope = sensorManager.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
        // Lagekompensierte Ausrichtung (nutzt intern Gyro, Accel und Magnetometer)
        rotationVectorSensor = sensorManager.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
        gravitySensor = sensorManager.getDefaultSensor(Sensor.TYPE_GRAVITY)
        motionSensor = sensorManager.getDefaultSensor(Sensor.TYPE_MOTION_DETECT)
        stepSensor = sensorManager.getDefaultSensor(Sensor.TYPE_STEP_DETECTOR)

        createNotificationChannel()

        movementDetector = MovementDetector(
            movingThreshold = 0.5,
            stationaryDurationMs = 30_000L,
            listener = object : MovementDetector.MovementListener {
                @SuppressLint("MissingPermission")
                override fun onMovementStarted() {
                    resumeLocationUpdates()
                    updateNotification(fusionFilter?.speed ?: 0.0, moving = true)
                }

                override fun onMovementStopped() {
                    if (energySaving) {
                        pauseLocationUpdates()
                        updateNotification(0.0, moving = false)
                    }
                }
            }
        )
    }

    @SuppressLint("MissingPermission")
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        finishMock(restoreRealSources = false)
        pauseRealSources()
        resetFilterState()

        energySaving = intent?.getBooleanExtra("energySaving", false) ?: energySaving
        activityModel = intent?.getStringExtra("activityModel")
            ?.let { runCatching { ActivityModel.valueOf(it.uppercase()) }.getOrNull() }
            ?: activityModel

        startForegroundWithNotification()
        if (intent?.getBooleanExtra("mockOnly", false) != true) {
            registerSensors()
            startLocationUpdates()
        }
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        finishMock(restoreRealSources = false)
        pauseRealSources()
        if (instance === this) instance = null
        listener = null
        synchronized(lock) { pendingFusionUpdates.clear() }
        super.onDestroy()
    }

    /** Setzt den kompletten Filter- und Sensorzustand zurück. */
    private fun resetFilterState() {
        fusionFilter = null
        altitudeEpoch = 0
        lastFix = null
        recoveryCandidate = null
        latestGpsSpeedMps = 0.0
        declinationRad = 0.0
        useMslAltitude = false
        lastImuTimestampNs = 0L
        latestYawRate = 0.0
        lastTiltTimestampNs = 0L
        hasOrientation = false
        lastDeviceAzimuthRad = Double.NaN
        lastPublishedHeadingRad = Double.NaN
        lastHeadingPublishNs = 0L
        lastPublishedTimeMs = 0L
        movementDetector.reset()
    }

    private fun pauseRealSources() {
        sensorManager.unregisterListener(this)
        locationCallback?.let { fusedLocationClient.removeLocationUpdates(it) }
        locationCallback = null
        locationUpdatesActive = false
    }

    @SuppressLint("MissingPermission")
    private fun resumeRealSources() {
        registerSensors()
        startLocationUpdates()
    }

    // ---- Notification -----------------------------------------------------

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID, "Location tracking", NotificationManager.IMPORTANCE_LOW
            ).apply { description = "Shows when background GPS/IMU tracking is active" }
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }

    private fun buildNotification(contentText: String = "Tracking location"): Notification =
        NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Be On Top")
            .setContentText(contentText)
            .setSmallIcon(R.drawable.ic_applogo)
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build()

    private fun startForegroundWithNotification() {
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun updateNotification(speedMps: Double, moving: Boolean = true) {
        val text =
            if (moving) "Speed: %.1f km/h".format(speedMps * 3.6) else "Stopped — tracking paused"
        getSystemService(NotificationManager::class.java)
            .notify(NOTIFICATION_ID, buildNotification(text))
    }

    // ---- IMU --------------------------------------------------------------

    private fun registerSensors() {
        linearAccelerometer?.let {
            sensorManager.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL)
        }
        gyroscope?.let {
            sensorManager.registerListener(this, it, SensorManager.SENSOR_DELAY_GAME)
        }
        rotationVectorSensor?.let {
            sensorManager.registerListener(this, it, SensorManager.SENSOR_DELAY_GAME)
        }
        stepSensor?.let {
            sensorManager.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL)
        }
        motionSensor?.let {
            sensorManager.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL)
        }
        /*gravitySensor?.let {
            sensorManager.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL)
        }*/
    }

    override fun onSensorChanged(event: SensorEvent) {
        val filter = fusionFilter ?: return // wartet auf den ersten GPS-Fix (Ursprung)
        when (event.sensor.type) {
            Sensor.TYPE_GYROSCOPE -> onGyroscope(event)
            Sensor.TYPE_LINEAR_ACCELERATION -> onLinearAcceleration(event, filter)
            Sensor.TYPE_ROTATION_VECTOR -> onRotationVector(event, filter)
            Sensor.TYPE_MOTION_DETECT -> onMotionDetected(event)
            Sensor.TYPE_STEP_DETECTOR -> onStepDetected(event)
        }
    }

    override fun onAccuracyChanged(sensor: Sensor, accuracy: Int) {}

    private fun onGyroscope(event: SensorEvent) {
        val gx = event.values[0]
        val gy = event.values[1]
        val gz = event.values[2]
        // Rate um die Welt-Hochachse (das Gerät kann gekippt sein). Das Gyro ist gegen den
        // Uhrzeigersinn positiv, yaw im Uhrzeigersinn, daher das Minus.
        val r = rotationMatrix
        val up = if (hasOrientation) r[6] * gx + r[7] * gy + r[8] * gz else gz
        latestYawRate = -up.toDouble()

        // Kipprate = Drehung um die horizontalen Achsen. Sie ändert die Lage zur Schwerkraft und
        // verfälscht die Gravitationsschätzung des Linear-Acceleration-Sensors. Reines Gieren
        // (Körperdrehung beim Gehen) zählt bewusst nicht.
        val norm2 = gx * gx + gy * gy + gz * gz
        val tiltRate = if (hasOrientation) sqrt(max(norm2 - up * up, 0f)) else sqrt(norm2)
        if (tiltRate > activityModel.tiltRateThresholdRadS.toFloat()) lastTiltTimestampNs = event.timestamp

        stationaryDetector.addRotationVectorSample(gx, gy, gz, event.timestamp)
    }

    private fun onMotionDetected(event: SensorEvent) {

    }

    private fun onStepDetected(event: SensorEvent) {

    }

    private fun onLinearAcceleration(event: SensorEvent, filter: GPSImu3DFusionFilter) {
        val ax = event.values[0].toDouble()
        val ay = event.values[1].toDouble()
        val az = event.values[2].toDouble()
        stationaryDetector.addAccelSample(event.values[0], event.values[1], event.values[2], event.timestamp)

        val previousNs = lastImuTimestampNs
        lastImuTimestampNs = event.timestamp
        if (previousNs == 0L) return
        val dt = (event.timestamp - previousNs) / 1_000_000_000.0
        if (dt <= 0.0 || dt >= 1.0) return

        // Meldet GPS klare Bewegung, hat der Stillstandsdetektor kein Vetorecht (ein ruhig gehaltenes
        // Handy, z. B. am Lenker, sieht sonst wie Stillstand aus und friert den Filter ein).
        val gpsConfirmsStationary =
            hasRecentGpsFix() && latestGpsSpeedMps < activityModel.zuptVetoSpeedMps
        val stationary = stationaryDetector.isStationary && gpsConfirmsStationary
        if (stationary || !hasOrientation) {
            filter.predict(
                accelEast = 0.0, accelNorth = 0.0, accelUp = 0.0,
                yawRate = latestYawRate, dt = dt
            )
        } else {
            val r = rotationMatrix
            // Die Rotationsmatrix bezieht sich auf magnetisch Nord, der Filter rechnet in
            // geografisch Nord: Horizontalanteil um die Deklination drehen.
            val eastMag = r[0] * ax + r[1] * ay + r[2] * az
            val northMag = r[3] * ax + r[4] * ay + r[5] * az
            val cd = cos(declinationRad)
            val sd = sin(declinationRad)
            val verticalTrusted =
                (event.timestamp - lastTiltTimestampNs) > VERTICAL_TRUST_DELAY_NS
            filter.predict(
                accelEast = eastMag * cd + northMag * sd,
                accelNorth = northMag * cd - eastMag * sd,
                accelUp = r[6] * ax + r[7] * ay + r[8] * az,
                yawRate = latestYawRate, dt = dt,
                verticalAccelTrusted = verticalTrusted
            )
        }
        // Verhindert Drift durch Accel-Rauschen/-Bias im Stillstand
        if (stationary) filter.applyZeroVelocityUpdate()

        publishUpdate(filter, headingRad = visualHeadingRad(filter))
    }

    private fun onRotationVector(event: SensorEvent, filter: GPSImu3DFusionFilter) {
        SensorManager.getRotationMatrixFromVector(rotationMatrix, event.values)
        SensorManager.getOrientation(rotationMatrix, orientationAngles)
        hasOrientation = true
        // Bewusst KEIN stationaryDetector.addRotationVectorSample hier: Die Komponenten des
        // Rotation-Vectors sind Quaternion-Anteile (lageabhängig), keine Drehraten. Der Detektor
        // bekommt seine Raten aus dem Gyro in onGyroscope.

        // Kompass-Konvention (0 = Nord, im Uhrzeigersinn), bezogen auf geografisch Nord
        val azimuthRad = orientationAngles[0].toDouble() + declinationRad
        lastDeviceAzimuthRad = azimuthRad
        if (latestGpsSpeedMps < 1.0) filter.correctYawWithDeviceOrientation(azimuthRad)

        val elapsedNs = event.timestamp - lastHeadingPublishNs
        val delta = if (lastPublishedHeadingRad.isNaN()) Double.POSITIVE_INFINITY
        else abs(atan2(sin(azimuthRad - lastPublishedHeadingRad), cos(azimuthRad - lastPublishedHeadingRad)))

        if (elapsedNs >= HEADING_PUBLISH_INTERVAL_NS && delta >= HEADING_PUBLISH_MIN_DELTA_RAD) {
            publishUpdate(filter, headingRad = azimuthRad)
            lastPublishedHeadingRad = azimuthRad
            lastHeadingPublishNs = event.timestamp
        }
    }

    private fun visualHeadingRad(filter: GPSImu3DFusionFilter): Double =
        if (lastDeviceAzimuthRad.isNaN()) filter.yaw else lastDeviceAzimuthRad

    // ---- GPS --------------------------------------------------------------

    @SuppressLint("MissingPermission")
    private fun startLocationUpdates() {
        val request = LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, 1000L)
            .setMinUpdateIntervalMillis(1000L)
            .build()
        val callback = object : LocationCallback() {
            override fun onLocationResult(result: LocationResult) {
                result.lastLocation?.let { processLocation(it) }
            }
        }
        locationRequest = request
        locationCallback = callback

        if (!hasLocationPermission()) {
            stopSelf() // Berechtigung fehlt oder wurde entzogen
            return
        }
        fusedLocationClient.requestLocationUpdates(request, callback, Looper.getMainLooper())
        locationUpdatesActive = true
    }

    /**
     * Höhe des Fixes im Bezug dieser Sitzung ([useMslAltitude]). Null, wenn der Fix sie im
     * gewählten Bezug nicht liefert: Dann lieber kein Höhen-Update als ein Bezugswechsel.
     */
    private fun altitudeOf(location: Location): Double? =
        (if (useMslAltitude) {
            if (Build.VERSION.SDK_INT >= 34 && location.hasMslAltitude())
                location.mslAltitudeMeters else null
        } else {
            if (location.hasAltitude()) location.altitude else null
        })?.takeIf { it.isFinite() }

    /** Gemeldete vertikale Genauigkeit, leicht aufgeblasen (die Werte sind meist zu optimistisch). */
    private fun verticalAccuracyOf(location: Location): Double {
        val reported =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && location.hasVerticalAccuracy())
                location.verticalAccuracyMeters.toDouble() else null
        return reported?.takeIf { it.isFinite() && it > 0 }
            ?.let { (it * 1.5).coerceAtLeast(3.0) } ?: trackingModel.altitudeNoiseMeters
    }

    /** Gemeinsamer Pfad für echte GPS-Fixes und den Mock. */
    private fun processLocation(location: Location) {
        val existing = fusionFilter
        if (!location.accuracy.isFinite() ||
            location.accuracy > MAX_GPS_ACCURACY_METERS ||
            (location.hasSpeed() &&
                (!location.speed.isFinite() ||
                    location.speed > trackingModel.maxTravelSpeedMps))
        ) {
            recoveryCandidate = null
            logRejectedGps("poor accuracy/speed", location)
            existing?.let {
                publishUpdate(
                    it,
                    headingRad = visualHeadingRad(it),
                    timestampMs = location.time
                )
            }
            return
        }

        if (existing == null) {
            val filter = createFilter(location)
            fusionFilter = filter
            lastFix = Location(location)
            latestGpsSpeedMps = if (location.hasSpeed()) location.speed.toDouble() else 0.0
            publishUpdate(
                filter,
                headingRad = visualHeadingRad(filter),
                isGpsUpdate = true,
                timestampMs = location.time
            )
            return
        }

        val filter = existing
        val acceptedFix = lastFix
        if (acceptedFix != null && location.elapsedRealtimeNanos <= acceptedFix.elapsedRealtimeNanos) {
            logRejectedGps("non-increasing GPS measurement time", location)
            return
        }

        if (acceptedFix != null && !isPlausibleGpsMovement(acceptedFix, location)) {
            recoveryCandidate = null
            logRejectedGps("impossible displacement from last accepted fix", location)
            publishUpdate(filter, headingRad = visualHeadingRad(filter), timestampMs = location.time)
            return
        }

        val gpsGapNs = acceptedFix?.let {
            location.elapsedRealtimeNanos - it.elapsedRealtimeNanos
        } ?: 0L
        if (acceptedFix != null &&
            (gpsGapNs > GPS_RECOVERY_GAP_NS || recoveryCandidate != null)
        ) {
            val candidate = recoveryCandidate
            if (candidate == null) {
                recoveryCandidate = Location(location)
                publishUpdate(
                    filter,
                    headingRad = visualHeadingRad(filter),
                    timestampMs = location.time
                )
                return
            }
            if (!isPlausibleGpsMovement(candidate, location)) {
                recoveryCandidate = Location(location)
                publishUpdate(
                    filter,
                    headingRad = visualHeadingRad(filter),
                    timestampMs = location.time
                )
                return
            }
            recoveryCandidate = null
        }

        // Only accepted GPS fixes may replace the raw-GPS reference or be exported as GPS.
        val result = filter.updateGps(
            lat = location.latitude,
            lon = location.longitude,
            altitudeMeters = altitudeOf(location),
            gpsSpeedMps = if (location.hasSpeed()) location.speed.toDouble() else null,
            gpsBearingRad = if (location.hasBearing())
                Math.toRadians(location.bearing.toDouble()) else null,
            horizontalAccuracyMeters = location.accuracy.toDouble(),
            verticalAccuracyMeters = verticalAccuracyOf(location),
            timestampNanos = location.elapsedRealtimeNanos
        )
        if (result !is GpsResult.Applied && result !is GpsResult.Reanchored) {
            logRejectedGps(result.toString(), location)
            publishUpdate(filter, headingRad = visualHeadingRad(filter), timestampMs = location.time)
            return
        }

        if (filter.altitudeReanchored) altitudeEpoch++
        lastFix = Location(location)
        latestGpsSpeedMps = if (location.hasSpeed()) location.speed.toDouble() else 0.0
        publishUpdate(
            filter,
            headingRad = visualHeadingRad(filter),
            isGpsUpdate = true,
            timestampMs = location.time
        )
    }

    private fun isPlausibleGpsMovement(previous: Location, current: Location): Boolean {
        val elapsedSeconds = if (
            current.elapsedRealtimeNanos > previous.elapsedRealtimeNanos
        ) {
            (current.elapsedRealtimeNanos - previous.elapsedRealtimeNanos) / 1_000_000_000.0
        } else {
            max(0.0, (current.time - previous.time) / 1000.0)
        }
        val accuracyAllowance = minOf(
            previous.accuracy.toDouble() + current.accuracy.toDouble(),
            MAX_GPS_ACCURACY_ALLOWANCE_METERS
        )
        val maxDistance =
            trackingModel.maxTravelSpeedMps * elapsedSeconds + accuracyAllowance
        return previous.distanceTo(current).toDouble() <= maxDistance
    }

    private fun logRejectedGps(reason: String, location: Location) {
        if (isDebuggable) {
            Log.d(
                TAG,
                "GPS fix rejected ($reason): accuracy=${location.accuracy}m " +
                    "speed=${if (location.hasSpeed()) location.speed else "n/a"}m/s"
            )
        }
    }

    private fun hasRecentGpsFix(): Boolean {
        val fix = lastFix ?: return false
        val ageNs = SystemClock.elapsedRealtimeNanos() - fix.elapsedRealtimeNanos
        return ageNs in 0..STATIONARY_GPS_CONFIRMATION_AGE_NS
    }

    /** Erster Fix legt den Ursprung der lokalen Tangentialebene und den Höhenbezug fest, kein Gating. */
    private fun createFilter(first: Location): GPSImu3DFusionFilter {
        useMslAltitude = Build.VERSION.SDK_INT >= 34 && first.hasMslAltitude()
        val altitude = altitudeOf(first)
        declinationRad = Math.toRadians(
            GeomagneticField(
                first.latitude.toFloat(),
                first.longitude.toFloat(),
                (if (first.hasAltitude()) first.altitude else 0.0).toFloat(),
                first.time
            ).declination.toDouble()
        )
        return GPSImu3DFusionFilter(
            originLat = first.latitude,
            originLon = first.longitude,
            initialAltitude = altitude,
            activityModel = trackingModel,
            initialAltitudeTimestampNanos = first.elapsedRealtimeNanos,
            initialAltitudeAccuracyMeters = verticalAccuracyOf(first)
        )
    }

    /** Stoppt GPS im Stillstand, der größte einzelne Akkuverbraucher dieses Service. */
    private fun pauseLocationUpdates() {
        if (!locationUpdatesActive) return
        locationCallback?.let { fusedLocationClient.removeLocationUpdates(it) }
        locationUpdatesActive = false
    }

    @SuppressLint("MissingPermission")
    private fun resumeLocationUpdates() {
        if (locationUpdatesActive || !hasLocationPermission()) return
        val request = locationRequest ?: return
        val callback = locationCallback ?: return
        fusedLocationClient.requestLocationUpdates(request, callback, Looper.getMainLooper())
        locationUpdatesActive = true
    }

    // Ein im Vordergrund gestarteter Foreground-Service braucht keine Background-Berechtigung
    private fun hasLocationPermission(): Boolean =
        ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION) ==
                PackageManager.PERMISSION_GRANTED

    // ---- Ausgabe ----------------------------------------------------------

    private fun publishUpdate(
        filter: GPSImu3DFusionFilter,
        headingRad: Double,
        isGpsUpdate: Boolean = false,
        timestampMs: Long = System.currentTimeMillis()
    ) {
        val (lat, lon) = filter.currentLatLon()
        val fix = lastFix.takeIf { isGpsUpdate }

        // Zeitstempel nie rückwärts: GPS-Fixes sind etwas älter als der letzte IMU-Update,
        // Dart würde sonst die Dauer zurücksetzen.
        val ts = maxOf(timestampMs, lastPublishedTimeMs)
        lastPublishedTimeMs = ts

        val headingDeg =
            ((Math.toDegrees(headingRad.takeIf { it.isFinite() } ?: 0.0) % 360.0) + 360.0) % 360.0
        val id = synchronized(lock) { ++nextFusionUpdateId }

        val gpsLat = fix?.latitude
        val gpsLon = fix?.longitude
        val gpsSpeed = fix?.takeIf { it.hasSpeed() }?.speed
        val gpsBearing = fix?.takeIf { it.hasBearing() }?.let { Math.toRadians(it.bearing.toDouble()) }
        val gpsAccuracy = fix?.accuracy
        val gpsAltitude = fix?.let { altitudeOf(it) }
        // Nur der Versuch liest die echte monotone Messzeit, nicht den geglätteten Event-Zeitstempel.
        val gpsMeasurementElapsedMs = if (isDebuggable) fix?.elapsedRealtimeNanos?.div(1_000_000L) else null
        val gpsReplayRunId = mockRunId.takeIf { mockRunning }
        val accuracy = filter.horizontalAccuracyMeters.toFloat()
        val altitude = filter.currentState.upMeters.takeIf { filter.hasAltitude && it.isFinite() }

        val now = SystemClock.elapsedRealtime()
        if (!mockRunning && now - lastNotifyMs >= NOTIFY_INTERVAL_MS) {
            lastNotifyMs = now
            updateNotification(filter.speed)
        }

        val l = listener
        if (l != null) {
            l.onFusionUpdate(
                id = id, lat = lat, lon = lon, timestampMs = ts,
                speedMps = filter.speed, yawRadians = filter.yaw,
                horizontalAccuracyMeters = accuracy, altitudeMeters = altitude,
                heading = headingDeg.toFloat(),
                originalGpsLatitude = gpsLat, originalGpsLongitude = gpsLon,
                originalGpsSpeedMps = gpsSpeed, originalGpsBearingRadians = gpsBearing,
                originalGpsAccuracyMeters = gpsAccuracy, originalGpsAltitudeMeters = gpsAltitude,
                gpsMeasurementElapsedMs = gpsMeasurementElapsedMs,
                gpsReplayRunId = gpsReplayRunId,
                isGpsUpdate = isGpsUpdate,
                altitudeEpoch = altitudeEpoch,
                isMock = mockRunning
            )
            // Weiches Snapping nur für die Kartendarstellung, der Filter bleibt unberührt
            referenceTrail?.let { trail ->
                TrailSnapper.snap(
                    position = LatLon(lat, lon),
                    headingRad = filter.yaw,
                    trail = trail
                )?.let { l.onSnappedPositionUpdate(it.lat, it.lon) }
            }
        } else if (isGpsUpdate) {
            // Dart braucht beim Resume nur die GPS-Updates
            val update = mapOf<String, Any?>(
                "id" to id, "lat" to lat, "lon" to lon,
                "speed" to filter.speed, "yaw" to filter.yaw,
                "accuracy" to accuracy, "alt" to altitude, "time" to ts,
                "heading" to headingDeg.toFloat(),
                "originalGpsLatitude" to gpsLat,
                "originalGpsLongitude" to gpsLon,
                "originalGpsSpeedMps" to gpsSpeed,
                "originalGpsBearingRadians" to gpsBearing,
                "originalGpsAccuracyMeters" to gpsAccuracy,
                "originalGpsAltitudeMeters" to gpsAltitude,
                "gpsMeasurementElapsedMs" to gpsMeasurementElapsedMs,
                "gpsReplayRunId" to gpsReplayRunId,
                "altitudeEpoch" to altitudeEpoch,
                "isMock" to mockRunning,
                "isGpsUpdate" to true,
                "inMotion" to inMotion,
                "steps" to steps
            )
            synchronized(lock) {
                pendingFusionUpdates.addLast(update)
                while (pendingFusionUpdates.size > MAX_PENDING) pendingFusionUpdates.pollFirst()
            }
        }
    }

    /**
     * Spielt GPX-Punkte durch denselben Pfad wie echtes GPS ab.
     * data: lat, lon, ele, dtMs pro Punkt (Stride 4), dtMs = Abstand zum Vorgänger.
     * Läuft auf dem Main-Looper wie LocationCallback und Sensoren, der Filter wird also nie
     * parallel angefasst. Ohne IMU schreibt `predict` mit Nullbeschleunigung zwischen den Fixes
     * die Zeit fort (Konstantgeschwindigkeitsmodell), sonst bleibt P klein und das Gating
     * verwirft echte Bewegung. [onDone] wird bei Ende UND bei Abbruch genau einmal aufgerufen.
     */
    fun startMock(
        data: DoubleArray,
        model: ActivityModel,
        intervalMs: Long,
        firstFixDelayMs: Long,
        posNoiseMeters: Double,
        altNoiseMeters: Double,
        onDone: () -> Unit,
    ) {
        if (!isDebuggable) { onDone(); return }
        if (mockRunning) finishMock(restoreRealSources = false)

        pauseRealSources()
        resetFilterState()
        mockActivityModel = model
        mockOnDone = onDone
        // A/B-Versuche trennen auch dann, wenn kein Live-Fix zwischen zwei Replays liegt.
        mockRunId = synchronized(lock) { nextFusionUpdateId + 1 }
        mockRunning = true

        val count = data.size / 4
        val rnd = java.util.Random(42)
        var simTimeMs = System.currentTimeMillis()
        val elapsedStartNs = SystemClock.elapsedRealtimeNanos()
        var simElapsedMs = 0L
        var index = 0
        var prevLat = 0.0
        var prevLon = 0.0
        val res = FloatArray(3)

        val step = object : Runnable {
            override fun run() {
                if (!mockRunning) return
                if (index >= count) {
                    finishMock(restoreRealSources = true)
                    return
                }

                val lat0 = data[index * 4]
                val lon0 = data[index * 4 + 1]
                val ele0 = data[index * 4 + 2]
                val dtMs = if (index == 0) 0L else data[index * 4 + 3].toLong()
                simTimeMs += dtMs
                simElapsedMs += dtMs

                // IMU-Ersatz: Zeit im Filter fortschreiben, in Teilschritten < 1 s
                val filter = fusionFilter
                if (filter != null && dtMs > 0) {
                    var remaining = dtMs.coerceAtMost(120_000L) / 1000.0
                    while (remaining > 1e-6) {
                        val h = minOf(remaining, 0.2)
                        filter.predict(
                            accelEast = 0.0, accelNorth = 0.0, accelUp = 0.0,
                            yawRate = 0.0, dt = h
                        )
                        remaining -= h
                    }
                }

                // Speed und Bearing aus den sauberen Punkten (echtes GPS liefert Doppler-Werte),
                // Rauschen nur auf Position und Höhe
                var mockSpeed = 0f
                var mockBearing = Float.NaN
                if (index > 0 && dtMs > 0) {
                    Location.distanceBetween(prevLat, prevLon, lat0, lon0, res)
                    mockSpeed = res[0] / (dtMs / 1000f)
                    if (mockSpeed >= 0.5f) mockBearing = (res[1] + 360f) % 360f
                }
                prevLat = lat0
                prevLon = lon0

                val noisyLat = lat0 + rnd.nextGaussian() * posNoiseMeters / 111_320.0
                val noisyLon = lon0 + rnd.nextGaussian() * posNoiseMeters /
                        (111_320.0 * Math.cos(Math.toRadians(lat0)))
                val noisyAlt = ele0 + (rnd.nextDouble() * 2 - 1) * altNoiseMeters

                val loc = Location("mock")
                loc.latitude = noisyLat
                loc.longitude = noisyLon
                if (noisyAlt.isFinite()) loc.altitude = noisyAlt
                loc.accuracy = 5f
                loc.speed = mockSpeed
                if (!mockBearing.isNaN()) loc.bearing = mockBearing
                loc.time = simTimeMs
                loc.elapsedRealtimeNanos = elapsedStartNs + simElapsedMs * 1_000_000L
                processLocation(loc)

                index++
                mockHandler.postDelayed(this, if (index == 1) firstFixDelayMs else intervalMs)
            }
        }
        mockHandler.post(step)
    }

    fun stopMock() {
        if (mockRunning) finishMock(restoreRealSources = true)
    }

    /** Beendet den Mock und meldet das Ende genau einmal an den Aufrufer zurück. */
    private fun finishMock(restoreRealSources: Boolean) {
        val wasRunning = mockRunning
        mockRunning = false
        mockActivityModel = null
        mockHandler.removeCallbacksAndMessages(null)
        val callback = mockOnDone
        mockOnDone = null
        if (wasRunning && restoreRealSources) {
            resetFilterState()
            resumeRealSources()
        }
        callback?.invoke()
    }
}