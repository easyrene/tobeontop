package com.simplebit.be_on_top

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.os.IBinder
import android.os.Looper
import androidx.annotation.RequiresPermission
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
import io.flutter.Log
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.sin

/**
 * Foreground service that fuses GPS and IMU data via an Extended Kalman Filter
 * and exposes the result to the rest of the app (e.g. a Flutter platform channel)
 * through [FusionUpdateListener].
 */
class GPSFusionForegroundService : Service(), SensorEventListener {

    companion object {
        private const val CHANNEL_ID = "gps_fusion_channel"
        private const val NOTIFICATION_ID = 1001

        /** Set this from wherever you bridge to Flutter (e.g. your MethodChannel handler). */
        var listener: FusionUpdateListener? = null
    }

    interface FusionUpdateListener {
        fun onFusionUpdate(
            lat: Double,
            lon: Double,
            speedMps: Double,
            yawRadians: Double,
            horizontalAccuracyMeters: Float,
            altitudeMeters: Double,
            originalGpsLatitude: Double?,
            originalGpsLongitude: Double?,
            originalGpsSpeedMps: Float?,
            originalGpsBearingRadians: Double?,
            originalGpsAccuracyMeters: Float?,
            originalGpsAltitudeMeters: Double?,
            isGpsUpdate: Boolean
        )
    }

    private lateinit var fusedLocationClient: FusedLocationProviderClient
    private lateinit var sensorManager: SensorManager
    private var accelerometer: Sensor? = null
    private var gyroscope: Sensor? = null
    private var pressureSensor: Sensor? = null
    private var rotationVectorSensor: Sensor? = null

    private var fusionFilter: GPSImu3DFusionFilter? = null
    private var lastBaroTimestampNs: Long = 0L

    private lateinit var movementDetector: MovementDetector
    private var locationUpdatesActive = false
    private var pendingLocationRequest: LocationRequest? = null
    private var lastImuTimestampNs: Long = 0L
    private var latestYawRate: Double = 0.0
    private var lastKnownAccuracy: Float = 0f
    private var lastKnownAltitude: Double = 0.0
    private var originalGpsLatitude: Double? = null
    private var originalGpsLongitude: Double? = null
    private var originalGpsSpeedMps: Float? = null
    private var originalGpsBearingRadians: Double? = null
    private var originalGpsAccuracyMeters: Float? = null
    private var originalGpsAltitudeMeters: Double? = null
    private var activityModel = ActivityModel.HIKING
    private val rotationMatrix = FloatArray(9)
    private var haveRotation = false
    private var latestGpsSpeedMps = 0.0
    private var lastPublishedHeadingRad = Double.NaN
    private var lastHeadingPublishTimestampNs = 0L

    private var locationCallback: LocationCallback? = null

    override fun onCreate() {
        super.onCreate()
        fusedLocationClient = LocationServices.getFusedLocationProviderClient(this)
        sensorManager = getSystemService(Context.SENSOR_SERVICE) as SensorManager
        accelerometer = sensorManager.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION)
        gyroscope = sensorManager.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
        pressureSensor = sensorManager.getDefaultSensor(Sensor.TYPE_PRESSURE)
        rotationVectorSensor = sensorManager.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)

        createNotificationChannel()

        movementDetector = MovementDetector(
            movingThreshold = 0.5,
            stationaryDurationMs = 30_000L,
            listener = object : MovementDetector.MovementListener {
                @RequiresPermission(allOf = [Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION])
                override fun onMovementStarted() {
                    resumeLocationUpdates()
                    updateNotification(fusionFilter?.speed ?: 0.0, moving = true)
                }
                override fun onMovementStopped() {
                    pauseLocationUpdates()
                    updateNotification(0.0, moving = false)
                }
            }
        )
    }

    @RequiresPermission(allOf = [Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION])
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        activityModel = intent?.getStringExtra("activityModel")?.let {
            runCatching { ActivityModel.valueOf(it.uppercase()) }.getOrNull()
        } ?: activityModel
        fusionFilter?.activityModel = activityModel
        movementDetector.reset()
        startForegroundWithNotification()
        registerSensors()
        startLocationUpdates()
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        sensorManager.unregisterListener(this)
        locationCallback?.let { fusedLocationClient.removeLocationUpdates(it) }
        super.onDestroy()
    }

    // ---- Notification -----------------------------------------------------

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Location tracking",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Shows when background GPS/IMU tracking is active"
            }
            val manager = getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(channel)
        }
    }

    private fun buildNotification(contentText: String = "Tracking location"): Notification {
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Be On Top")
            .setContentText(contentText)
            .setSmallIcon(R.drawable.ic_applogo)
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build()
    }

    private fun startForegroundWithNotification() {
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun updateNotification(speedMps: Double, moving: Boolean = true) {
        val text = if (moving) "Speed: %.1f km/h".format(speedMps * 3.6) else "Stopped — tracking paused"
        val manager = getSystemService(NotificationManager::class.java)
        manager.notify(NOTIFICATION_ID, buildNotification(text))
    }

    // ---- IMU ----------------------------------------------------------------

    private fun registerSensors() {
        sensorManager.registerListener(this, accelerometer, SensorManager.SENSOR_DELAY_GAME)
        sensorManager.registerListener(this, gyroscope, SensorManager.SENSOR_DELAY_GAME)
        sensorManager.registerListener(this, rotationVectorSensor, SensorManager.SENSOR_DELAY_GAME)
        // Not every device has a barometer — null-check and just fall back to GPS-only altitude.
        pressureSensor?.let {
            sensorManager.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL)
        }
    }

    override fun onSensorChanged(event: SensorEvent) {
        when (event.sensor.type) {
            Sensor.TYPE_GYROSCOPE -> {
                latestYawRate = event.values[2].toDouble()
            }
            Sensor.TYPE_PRESSURE -> {
                // Barometer altitude is not calibrated to the current sea-level
                // pressure and must not shift the GPS altitude baseline.
            }
            Sensor.TYPE_LINEAR_ACCELERATION -> {
                val accelX = event.values[0].toDouble()
                val accelY = event.values[1].toDouble()
                val accelZ = event.values[2].toDouble()

                Log.d("Acceleration", "$accelX $accelY $accelZ")
                // Movement detection must run regardless of whether we have a GPS origin yet.
                movementDetector.onAccelerometerSample(accelX, accelY, accelZ, event.timestamp)

                val filter = fusionFilter ?: return // only the predict step needs the origin
                val nowNs = event.timestamp
                if (lastImuTimestampNs != 0L) {
                    val dt = (nowNs - lastImuTimestampNs) / 1_000_000_000.0
                    if (dt > 0 && dt < 1.0 && movementDetector.isMoving) {
                        filter.predict(
                            accelEast = rotationMatrix[0] * accelX + rotationMatrix[1] * accelY + rotationMatrix[2] * accelZ,
                            accelNorth = rotationMatrix[3] * accelX + rotationMatrix[4] * accelY + rotationMatrix[5] * accelZ,
                            accelUp = rotationMatrix[6] * accelX + rotationMatrix[7] * accelY + rotationMatrix[8] * accelZ,
                            yawRate = latestYawRate,
                            dt = dt
                        )
                        if (!movementDetector.isMoving) filter.applyZeroVelocityUpdate()
                        publishUpdate(filter)
                    }
                }
                lastImuTimestampNs = nowNs
            }
            Sensor.TYPE_ROTATION_VECTOR -> {
                SensorManager.getRotationMatrixFromVector(rotationMatrix, event.values)
                haveRotation = true
                val orientation = FloatArray(3)
                SensorManager.getOrientation(rotationMatrix, orientation)
                Log.d("Rotation", rotationMatrix.contentToString())
                val filter = fusionFilter ?: return
                val azimuthRad = orientation[0].toDouble()
                if (latestGpsSpeedMps < 1.0) {
                    filter.correctYawWithDeviceOrientation(azimuthRad)
                    val elapsedNs = event.timestamp - lastHeadingPublishTimestampNs
                    val headingDelta = if (lastPublishedHeadingRad.isNaN()) Double.POSITIVE_INFINITY else
                        abs(atan2(sin(azimuthRad - lastPublishedHeadingRad), cos(azimuthRad - lastPublishedHeadingRad)))
                    if (elapsedNs >= 50_000_000L && headingDelta >= Math.toRadians(0.5)) {
                        publishUpdate(filter, updateNotification = false, headingRad = azimuthRad)
                        lastPublishedHeadingRad = azimuthRad
                        lastHeadingPublishTimestampNs = event.timestamp
                    }
                }
            }
        }
    }

    override fun onAccuracyChanged(sensor: Sensor, accuracy: Int) {
        Log.d("Accuracy", accuracy.toString())
    }

    // ---- GPS ------------------------------------------------------------

    @RequiresPermission(allOf = [Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION])
    private fun startLocationUpdates() {
        val request = LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, 1000L)
            .setMinUpdateIntervalMillis(500L)
            .build()
        pendingLocationRequest = request

        val callback = object : LocationCallback() {
            override fun onLocationResult(result: LocationResult) {
                val location = result.lastLocation ?: return
                Log.d("Locationupdate","$location.accuracy $location.speed, $location.altitude, ${location.latitude} ${location.longitude} ${location.speed}")
                originalGpsLatitude = location.latitude
                originalGpsLongitude = location.longitude
                originalGpsSpeedMps = if (location.hasSpeed()) location.speed else null
                originalGpsBearingRadians = if (location.hasBearing()) Math.toRadians(location.bearing.toDouble()) else null
                originalGpsAccuracyMeters = location.accuracy
                originalGpsAltitudeMeters = if (location.hasAltitude()) location.altitude else null
                lastKnownAccuracy = location.accuracy
                if (location.hasAltitude()) {
                    lastKnownAltitude = location.altitude
                }

                val filter = fusionFilter
                if (filter == null) {
                    // First fix establishes the local tangent-plane origin.
                    fusionFilter = GPSImu3DFusionFilter(
                        originLat = location.latitude,
                        originLon = location.longitude,
                        initialAltitude = if (location.hasAltitude()) location.altitude else null,
                        activityModel = activityModel,
                        initialAltitudeTimestampNanos = location.elapsedRealtimeNanos
                    )
                } else {
                    filter.updateGps(
                        lat = location.latitude,
                        lon = location.longitude,
                        altitudeMeters = if (location.hasAltitude()) location.altitude else null,
                        gpsSpeedMps = if (location.hasSpeed()) location.speed.toDouble() else null,
                        gpsBearingRad = if (location.hasBearing())
                            Math.toRadians(location.bearing.toDouble()) else null,
                        horizontalAccuracyMeters = location.accuracy.toDouble(),
                        timestampNanos = location.elapsedRealtimeNanos
                    )
                    latestGpsSpeedMps = if (location.hasSpeed()) location.speed.toDouble() else 0.0
                    publishUpdate(filter, isGpsUpdate = true)
                }
            }
        }
        locationCallback = callback

        if (hasLocationPermission()) {
            fusedLocationClient.requestLocationUpdates(request, callback, Looper.getMainLooper())
            locationUpdatesActive = true
        } else {
            // Permission was revoked (or never granted) between the caller's check and
            // this service actually starting — bail out rather than crash.
            stopSelf()
        }
    }

    /** Stops GPS updates while stationary — the biggest single battery cost in this service. */
    private fun pauseLocationUpdates() {
        if (!locationUpdatesActive) return
        locationCallback?.let { fusedLocationClient.removeLocationUpdates(it) }
        locationUpdatesActive = false
    }

    /** Resumes GPS updates once movement is detected again. */
    @RequiresPermission(allOf = [Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION])
    private fun resumeLocationUpdates() {
        if (locationUpdatesActive) return
        val request = pendingLocationRequest ?: return
        val callback = locationCallback ?: return
        if (hasLocationPermission()) {
            fusedLocationClient.requestLocationUpdates(request, callback, Looper.getMainLooper())
            locationUpdatesActive = true
        }
    }

    private fun hasLocationPermission(): Boolean {
        val fine = ContextCompat.checkSelfPermission(
            this, Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        val background = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ContextCompat.checkSelfPermission(
                this, Manifest.permission.ACCESS_BACKGROUND_LOCATION
            ) == PackageManager.PERMISSION_GRANTED
        } else true // no separate background permission before Android 10
        return fine && background
    }

    // ---- Output -----------------------------------------------------------

    private fun publishUpdate(
        filter: GPSImu3DFusionFilter,
        updateNotification: Boolean = true,
        headingRad: Double = filter.yaw,
        isGpsUpdate: Boolean = false
    ) {
        val (lat, lon) = filter.currentLatLon()

        if (updateNotification) updateNotification(filter.speed)
        listener?.onFusionUpdate(
            lat = lat,
            lon = lon,
            speedMps = filter.speed,
            yawRadians = headingRad,
            horizontalAccuracyMeters = lastKnownAccuracy,
            altitudeMeters = filter.currentState.upMeters,
            originalGpsLatitude = originalGpsLatitude,
            originalGpsLongitude = originalGpsLongitude,
            originalGpsSpeedMps = originalGpsSpeedMps,
            originalGpsBearingRadians = originalGpsBearingRadians,
            originalGpsAccuracyMeters = originalGpsAccuracyMeters,
            originalGpsAltitudeMeters = originalGpsAltitudeMeters,
            isGpsUpdate = isGpsUpdate
        )
    }
}