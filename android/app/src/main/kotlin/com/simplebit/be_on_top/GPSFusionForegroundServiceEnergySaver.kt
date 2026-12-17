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
import android.hardware.TriggerEvent
import android.hardware.TriggerEventListener
import android.location.Location
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import android.util.Log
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
 *
 * Zeitstempel: Alle Updates tragen Wandzeit = Offset + elapsedRealtime (eine monotone Uhr).
 * GPS-Updates stehen auf der Messzeit des Fixes, alle anderen auf "jetzt". Nach vorn
 * geklammert wird nur, damit die Folge nie rückwärts läuft (siehe [publishUpdate]).
 */
class GPSFusionForegroundServiceEnergySaver : Service(), SensorEventListener {

    companion object {
        private const val TAG = "GPSFusion"
        private const val CHANNEL_ID = "gps_fusion_channel"
        private const val NOTIFICATION_ID = 1001
        private const val MAX_PENDING = 36_000 // 10 h bei einem GPS-Fix pro Sekunde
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
            gpsMeasurementTimeMs: Long?,
            gpsMeasurementElapsedMs: Long?,
            gpsMeasurementElapsedNanos: Long?,
            gpsReplayRunId: Long?,
            isGpsUpdate: Boolean,
            altitudeEpoch: Int,
            inMotion: Boolean,
            steps: Int,
            isMock: Boolean
        )

        /** Nur relevant, wenn [referenceTrail] gesetzt ist. */
        fun onSnappedPositionUpdate(lat: Double, lon: Double) {}
    }

    private val isDebuggable: Boolean
        get() = (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
    private lateinit var fusedLocationClient: FusedLocationProviderClient
    private lateinit var sensorManager: SensorManager
    private lateinit var movementDetector: MovementDetector
    private val stationaryDetector = StationaryDetector()

    private var linearAccelerometer: Sensor? = null
    private var gyroscope: Sensor? = null
    private var rotationVectorSensor: Sensor? = null
    private var motionSensor: Sensor? = null
    private var stationarySensor: Sensor? = null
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
    private var steps = 0
    private var inMotion = false

    // Trigger-Sensoren lösen nur einmal aus und müssen danach neu angefordert werden.
    // Motion und Stationary wechseln sich ab und halten so [inMotion] aktuell.
    private val motionTrigger: TriggerEventListener = object : TriggerEventListener() {
        override fun onTrigger(event: TriggerEvent) {
            inMotion = true
            armTrigger(stationarySensor, stationaryTrigger)
        }
    }
    private val stationaryTrigger: TriggerEventListener = object : TriggerEventListener() {
        override fun onTrigger(event: TriggerEvent) {
            inMotion = false
            armTrigger(motionSensor, motionTrigger)
        }
    }

    private fun armTrigger(sensor: Sensor?, trigger: TriggerEventListener) {
        sensor?.let { sensorManager.requestTriggerSensor(trigger, it) }
    }

    // Ausgabe
    /** Offset Wandzeit <-> elapsedRealtime, pro Sitzung einmal bestimmt. */
    private var wallOffsetMs = 0L
    private var lastPublishedTimeMs = 0L
    private var lastNotifyMs = 0L

    // Debug-Mock
    private val mockHandler = Handler(Looper.getMainLooper())
    @Volatile private var mockRunning = false
    private var mockRunId = 0L
    private var mockOnDone: (() -> Unit)? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
        fusedLocationClient = LocationServices.getFusedLocationProviderClient(this)
        sensorManager = getSystemService(Context.SENSOR_SERVICE) as SensorManager
        linearAccelerometer = sensorManager.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION)
        gyroscope = sensorManager.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
        // Lagekompensierte Ausrichtung (nutzt intern Gyro, Accel und Magnetometer)
        rotationVectorSensor = sensorManager.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
        motionSensor = sensorManager.getDefaultSensor(Sensor.TYPE_MOTION_DETECT)
        stationarySensor = sensorManager.getDefaultSensor(Sensor.TYPE_STATIONARY_DETECT) // API 24+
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

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        finishMock(restoreRealSources = false)
        pauseRealSources()
        resetFilterState()

        energySaving = intent?.getBooleanExtra("energySaving", false) ?: energySaving
        activityModel = intent?.getStringExtra("activityModel")
            ?.let { runCatching { ActivityModel.valueOf(it.uppercase()) }.getOrNull() }
            ?: activityModel

        startForegroundWithNotification()
        if (intent?.getBooleanExtra("mockOnly", false) != true) resumeRealSources()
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
        //wallOffsetMs = System.currentTimeMillis() - SystemClock.elapsedRealtime()
        movementDetector.reset()
        steps = 0
    }

    private fun pauseRealSources() {
        sensorManager.unregisterListener(this)
        // unregisterListener erfasst Trigger-Sensoren nicht, sie müssen einzeln abbestellt werden
        motionSensor?.let { sensorManager.cancelTriggerSensor(motionTrigger, it) }
        stationarySensor?.let { sensorManager.cancelTriggerSensor(stationaryTrigger, it) }
        locationCallback?.let { fusedLocationClient.removeLocationUpdates(it) }
        locationCallback = null
        locationUpdatesActive = false
    }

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
        fun register(sensor: Sensor?, delay: Int) {
            sensor?.let { sensorManager.registerListener(this, it, delay) }
        }
        register(linearAccelerometer, SensorManager.SENSOR_DELAY_NORMAL)
        register(gyroscope, SensorManager.SENSOR_DELAY_GAME)
        register(rotationVectorSensor, SensorManager.SENSOR_DELAY_GAME)
        // Schritte zählen nur beim Gehen und Laufen, bei anderen Profilen spart es Akku.
        if (activityModel == ActivityModel.HIKING || activityModel == ActivityModel.RUNNING) {
            register(stepSensor, SensorManager.SENSOR_DELAY_NORMAL)
        }
        // Start im Zustand "steht": Motion löst nach anhaltender Bewegung aus.
        inMotion = false
        armTrigger(motionSensor, motionTrigger)
    }

    override fun onSensorChanged(event: SensorEvent) {
        val filter = fusionFilter ?: return // wartet auf den ersten GPS-Fix (Ursprung)
        when (event.sensor.type) {
            Sensor.TYPE_GYROSCOPE -> onGyroscope(event)
            Sensor.TYPE_LINEAR_ACCELERATION -> onLinearAcceleration(event, filter)
            Sensor.TYPE_ROTATION_VECTOR -> onRotationVector(event, filter)
            Sensor.TYPE_STEP_DETECTOR -> onStepDetected(event)
        }
    }

    override fun onAccuracyChanged(sensor: Sensor, accuracy: Int) {}

    private fun onStepDetected(event: SensorEvent) {
        steps++
    }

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
        if (tiltRate > activityModel.tiltRateThresholdRadS.toFloat()) {
            lastTiltTimestampNs = event.timestamp
        }

        stationaryDetector.addRotationVectorSample(gx, gy, gz, event.timestamp)
    }

    private fun onLinearAcceleration(event: SensorEvent, filter: GPSImu3DFusionFilter) {
        val ax = event.values[0].toDouble()
        val ay = event.values[1].toDouble()
        val az = event.values[2].toDouble()
        stationaryDetector.addAccelSample(
            event.values[0], event.values[1], event.values[2], event.timestamp
        )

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
            filter.predict(
                accelEast = eastMag * cd + northMag * sd,
                accelNorth = northMag * cd - eastMag * sd,
                accelUp = r[6] * ax + r[7] * ay + r[8] * az,
                yawRate = latestYawRate, dt = dt,
                verticalAccelTrusted =
                    (event.timestamp - lastTiltTimestampNs) > VERTICAL_TRUST_DELAY_NS
            )
        }
        // Verhindert Drift durch Accel-Rauschen/-Bias im Stillstand
        if (stationary) filter.applyZeroVelocityUpdate()

        publishState(filter)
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
        if (!hasLocationPermission()) {
            stopSelf()
            return
        }
        val request = LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, 1000L)
            .setMinUpdateIntervalMillis(1000L)
            .build()
        val callback = object : LocationCallback() {
            override fun onLocationResult(result: LocationResult) {
                // locations ist nie leer; lastLocation wäre nur dessen letztes Element.
                result.locations.sortedBy { it.elapsedRealtimeNanos }.forEach(::processLocation)
            }
        }
        locationRequest = request
        locationCallback = callback
        fusedLocationClient.requestLocationUpdates(request, callback, Looper.getMainLooper())
        locationUpdatesActive = true
    }

    private val Location.speedOrNull: Float? get() = if (hasSpeed()) speed else null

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
        val filter = fusionFilter
        val speed = location.speedOrNull
        if (!location.accuracy.isFinite() ||
            location.accuracy > MAX_GPS_ACCURACY_METERS ||
            (speed != null && (!speed.isFinite() || speed > trackingModel.maxTravelSpeedMps))
        ) {
            reject(filter, "poor accuracy/speed", location)
            return
        }

        // Der erste Fix legt Ursprung und Höhenbezug fest, kein Gating.
        if (filter == null) {
            createFilter(location).also { fusionFilter = it; acceptFix(it, location) }
            return
        }

        lastFix?.let { accepted ->
            if (location.elapsedRealtimeNanos <= accepted.elapsedRealtimeNanos) {
                logRejectedGps("non-increasing GPS measurement time", location)
                return
            }
            if (!isPlausibleGpsMovement(accepted, location)) {
                reject(filter, "impossible displacement from last accepted fix", location)
                return
            }
            if (!recoveryConfirmed(accepted, location)) {
                publishState(filter)
                return
            }
        }

        // Nur akzeptierte Fixes dürfen die GPS-Referenz ersetzen oder als GPS exportiert werden.
        val result = filter.updateGps(
            lat = location.latitude,
            lon = location.longitude,
            altitudeMeters = altitudeOf(location),
            gpsSpeedMps = speed?.toDouble(),
            gpsBearingRad = if (location.hasBearing())
                Math.toRadians(location.bearing.toDouble()) else null,
            horizontalAccuracyMeters = location.accuracy.toDouble(),
            verticalAccuracyMeters = verticalAccuracyOf(location),
            timestampNanos = location.elapsedRealtimeNanos
        )
        if (result !is GpsResult.Applied && result !is GpsResult.Reanchored) {
            val reason = when (result) {
                is GpsResult.Rejected -> buildString {
                    append(
                        "mahalanobis(combined=${result.mahalanobis}, " +
                            "hard=${result.hardThreshold}, "
                    )
                    append(
                        "position=${result.positionMahalanobis}, " +
                            "positionResidualEast=${result.eastPositionResidualMeters}m, " +
                            "positionResidualNorth=${result.northPositionResidualMeters}m"
                    )
                    result.velocityMahalanobis?.let {
                        append(
                            ", velocity=$it, " +
                                "velocityResidualEast=${result.eastVelocityResidualMps}m/s, " +
                                "velocityResidualNorth=${result.northVelocityResidualMps}m/s"
                        )
                    }
                    append(')')
                }
                else -> result.toString()
            }
            reject(filter, reason, location)
            return
        }
        if (filter.altitudeReanchored) altitudeEpoch++
        acceptFix(filter, location)
    }

    /**
     * Nach einer GPS-Lücke (oder bei offenem Kandidaten) müssen zwei plausible Fixes
     * hintereinander kommen, bevor wieder ein Fix akzeptiert wird.
     */
    private fun recoveryConfirmed(accepted: Location, location: Location): Boolean {
        val gapNs = location.elapsedRealtimeNanos - accepted.elapsedRealtimeNanos
        val candidate = recoveryCandidate
        if (gapNs <= GPS_RECOVERY_GAP_NS && candidate == null) return true
        recoveryCandidate = Location(location)
        if (candidate == null || !isPlausibleGpsMovement(candidate, location)) return false
        recoveryCandidate = null
        return true
    }

    private fun acceptFix(filter: GPSImu3DFusionFilter, location: Location) {
        val fix = Location(location)
        lastFix = fix
        latestGpsSpeedMps = fix.speedOrNull?.toDouble() ?: 0.0
        publishUpdate(filter, visualHeadingRad(filter), gpsFix = fix)
    }

    /** Abgelehnter Fix: Zustand trotzdem als Nicht-GPS-Update weitergeben, ohne Fix-Zeit. */
    private fun reject(filter: GPSImu3DFusionFilter?, reason: String, location: Location) {
        recoveryCandidate = null
        logRejectedGps(reason, location)
        filter?.let(::publishState)
    }

    private fun isPlausibleGpsMovement(previous: Location, current: Location): Boolean {
        val elapsedSeconds =
            max(0L, current.elapsedRealtimeNanos - previous.elapsedRealtimeNanos) / 1e9
        val accuracyAllowance = minOf(
            previous.accuracy.toDouble() + current.accuracy.toDouble(),
            MAX_GPS_ACCURACY_ALLOWANCE_METERS
        )
        return previous.distanceTo(current) <=
                trackingModel.maxTravelSpeedMps * elapsedSeconds + accuracyAllowance
    }

    private fun logRejectedGps(reason: String, location: Location) {
        if (isDebuggable) {
            Log.d(
                TAG,
                "GPS fix rejected ($reason): accuracy=${location.accuracy}m " +
                        "speed=${location.speedOrNull ?: "n/a"}m/s " +
                        "bearing=${if (location.hasBearing()) location.bearing else "n/a"}"
            )
        }
    }

    private fun hasRecentGpsFix(): Boolean {
        val fix = lastFix ?: return false
        val ageNs = SystemClock.elapsedRealtimeNanos() - fix.elapsedRealtimeNanos
        return ageNs in 0..STATIONARY_GPS_CONFIRMATION_AGE_NS
    }

    private fun createFilter(first: Location): GPSImu3DFusionFilter {
        useMslAltitude = Build.VERSION.SDK_INT >= 34 && first.hasMslAltitude()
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
            initialAltitude = altitudeOf(first),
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

    private fun publishState(filter: GPSImu3DFusionFilter) =
        publishUpdate(filter, headingRad = visualHeadingRad(filter))

    /** [gpsFix] gesetzt = GPS-Update (nur akzeptierte Fixes). */
    private fun publishUpdate(filter: GPSImu3DFusionFilter, headingRad: Double,
        gpsFix: Location? = null
    ) {
        val (lat, lon) = filter.currentLatLon()

        // GPS-Updates: Messzeit des Fixes. Alle anderen: jetzt. Beides auf derselben Uhr
        // (elapsedRealtime), die weder springt noch mit der Systemzeit wandert. Das max()
        // hält die Folge monoton: Ein Fix kommt meist 0,1 bis 1 s nach seiner Messung und wäre
        // sonst älter als das letzte IMU-Update, Dart würde ihn verwerfen oder die Dauer
        // zurücksetzen. Die echte Messzeit steckt in gpsMeasurement*.
        val elapsedNs = gpsFix?.elapsedRealtimeNanos ?: SystemClock.elapsedRealtimeNanos()
        val ts = max(wallOffsetMs + elapsedNs / 1_000_000L, lastPublishedTimeMs)
        lastPublishedTimeMs = ts

        val headingDeg =
            ((Math.toDegrees(headingRad.takeIf { it.isFinite() } ?: 0.0) % 360.0) + 360.0) % 360.0
        val id = synchronized(lock) { ++nextFusionUpdateId }

        val isGpsUpdate = gpsFix != null
        val gpsLat = gpsFix?.latitude
        val gpsLon = gpsFix?.longitude
        val gpsSpeed = gpsFix?.speedOrNull
        val gpsBearing = gpsFix?.takeIf { it.hasBearing() }?.let { Math.toRadians(it.bearing.toDouble()) }
        val gpsAccuracy = gpsFix?.accuracy
        val gpsAltitude = gpsFix?.let { altitudeOf(it) }
        val gpsMeasurementTimeMs = gpsFix?.time
        val gpsMeasurementElapsedNanos = gpsFix?.elapsedRealtimeNanos
        val gpsMeasurementElapsedMs =
            if (isDebuggable) gpsMeasurementElapsedNanos?.div(1_000_000L) else null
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
                gpsMeasurementTimeMs = gpsMeasurementTimeMs,
                gpsMeasurementElapsedMs = gpsMeasurementElapsedMs,
                gpsMeasurementElapsedNanos = gpsMeasurementElapsedNanos,
                gpsReplayRunId = gpsReplayRunId,
                isGpsUpdate = isGpsUpdate,
                altitudeEpoch = altitudeEpoch,
                inMotion = inMotion,
                steps = steps,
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
                "gpsMeasurementTimeMs" to gpsMeasurementTimeMs,
                "gpsMeasurementElapsedMs" to gpsMeasurementElapsedMs,
                "gpsMeasurementElapsedNanos" to gpsMeasurementElapsedNanos,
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

    // ---- Debug-Mock -------------------------------------------------------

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

                val noisyAlt = ele0 + (rnd.nextDouble() * 2 - 1) * altNoiseMeters
                val loc = Location("mock").apply {
                    latitude = lat0 + rnd.nextGaussian() * posNoiseMeters / 111_320.0
                    longitude = lon0 + rnd.nextGaussian() * posNoiseMeters /
                            (111_320.0 * cos(Math.toRadians(lat0)))
                    if (noisyAlt.isFinite()) altitude = noisyAlt
                    accuracy = 5f
                    speed = mockSpeed
                    if (!mockBearing.isNaN()) bearing = mockBearing
                    elapsedRealtimeNanos = elapsedStartNs + simElapsedMs * 1_000_000L
                    time = wallOffsetMs + elapsedRealtimeNanos / 1_000_000L
                }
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