package com.simplebit.be_on_top

import SatelliteHelper
import android.content.Context
import android.content.pm.ApplicationInfo
import android.content.Intent
import android.hardware.Sensor
import android.hardware.SensorManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import android.os.PowerManager
import android.provider.Settings
import android.provider.OpenableColumns
import com.simplebit.be_on_top.mock.GPXParser
import com.simplebit.be_on_top.movement.ActivityType
import com.simplebit.be_on_top.movement.MovementCalculator
import com.simplebit.be_on_top.location.ActivityModel
import java.io.ByteArrayOutputStream


class MainActivity : FlutterActivity() {
    private val METHOD_CHANNEL = "com.simplebit.be_on_top/methods"
    private val EVENT_CHANNEL = "com.simplebit.be_on_top/events"
    private val ROUTE_FILE_EVENT_CHANNEL = "com.simplebit.be_on_top/route_files"
    //private val SENSOR_EVENTS = "com.simplebit.be_on_top/sensors"
    private var fusionEventSink: EventChannel.EventSink? = null
    private var routeFileEventSink: EventChannel.EventSink? = null
    private val pendingRouteFiles = mutableListOf<Uri>()
    private val mainHandler = Handler(Looper.getMainLooper())
    private lateinit var satelliteHelper: SatelliteHelper

    private fun handleRouteFileIntent(intent: Intent?) {
        if (intent?.action != Intent.ACTION_VIEW) return
        val uri = intent.data ?: return
        if (routeFileEventSink == null) {
            pendingRouteFiles.add(uri)
        } else {
            deliverRouteFile(uri)
        }
    }

    private fun deliverRouteFile(uri: Uri) {
        Thread {
            try {
                var fileName = uri.lastPathSegment?.substringAfterLast('/') ?: "route.gpx"
                if (uri.scheme == "content") {
                    contentResolver.query(
                        uri,
                        arrayOf(OpenableColumns.DISPLAY_NAME),
                        null,
                        null,
                        null
                    )?.use { cursor ->
                        if (cursor.moveToFirst()) {
                            val nameIndex = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                            if (nameIndex >= 0) fileName = cursor.getString(nameIndex) ?: fileName
                        }
                    }
                }

                val mimeType = contentResolver.getType(uri)
                if (!fileName.endsWith(".gpx", ignoreCase = true) &&
                    mimeType != "application/gpx+xml"
                ) {
                    throw IllegalArgumentException("Die ausgewählte Datei ist keine GPX-Datei.")
                }

                val bytes = contentResolver.openInputStream(uri)?.use { input ->
                    ByteArrayOutputStream().use { output ->
                        input.copyTo(output)
                        output.toByteArray()
                    }
                } ?: throw IllegalArgumentException("Die GPX-Datei konnte nicht gelesen werden.")

                mainHandler.post {
                    routeFileEventSink?.success(mapOf("name" to fileName, "bytes" to bytes))
                        ?: pendingRouteFiles.add(uri)
                }
            } catch (error: Exception) {
                mainHandler.post {
                    routeFileEventSink?.error(
                        "ROUTE_FILE_OPEN_FAILED",
                        error.message ?: "Die GPX-Datei konnte nicht geöffnet werden.",
                        null
                    )
                }
            }
        }.start()
    }

    private fun attachFusionListener() {
        val sink = fusionEventSink ?: return
        GPSFusionForegroundServiceEnergySaver.listener = object : GPSFusionForegroundServiceEnergySaver.FusionUpdateListener {
            override fun onFusionUpdate(
                id: Long, lat: Double, lon: Double, timestampMs: Long, speedMps: Double,
                yawRadians: Double, horizontalAccuracyMeters: Float, altitudeMeters: Double?,
                heading: Float,
                originalGpsLatitude: Double?, originalGpsLongitude: Double?,
                originalGpsSpeedMps: Float?, originalGpsBearingRadians: Double?,
                originalGpsAccuracyMeters: Float?, originalGpsAltitudeMeters: Double?,
                gpsMeasurementTimeMs: Long?,
                gpsMeasurementElapsedMs: Long?,
                gpsMeasurementElapsedNanos: Long?,
                gpsReplayRunId: Long?,
                isGpsUpdate: Boolean,
                altitudeEpoch: Int,
                inMotion: Boolean,
                steps: Int,
                isMock: Boolean,
            ) {
                sink.success(sanitizeForFlutter(mapOf(
                    "id" to id,
                    "lat" to lat,
                    "lon" to lon,
                    "speed" to speedMps,
                    "yaw" to yawRadians,
                    "accuracy" to horizontalAccuracyMeters,
                    "alt" to altitudeMeters,
                    "time" to timestampMs,
                    "heading" to heading,
                    "originalGpsLatitude" to originalGpsLatitude,
                    "originalGpsLongitude" to originalGpsLongitude,
                    "originalGpsSpeedMps" to originalGpsSpeedMps,
                    "originalGpsBearingRadians" to originalGpsBearingRadians,
                    "originalGpsAccuracyMeters" to originalGpsAccuracyMeters,
                    "originalGpsAltitudeMeters" to originalGpsAltitudeMeters,
                    "gpsMeasurementTimeMs" to gpsMeasurementTimeMs,
                    "gpsMeasurementElapsedMs" to gpsMeasurementElapsedMs,
                    "gpsMeasurementElapsedNanos" to gpsMeasurementElapsedNanos,
                    "gpsReplayRunId" to gpsReplayRunId,
                    "altitudeEpoch" to altitudeEpoch,
                    "isMock" to isMock,
                    "isGpsUpdate" to isGpsUpdate,
                    "totalSat" to satelliteHelper.total,
                    "used" to satelliteHelper.used,
                    "steps" to steps,
                    "inMotion" to inMotion
                )))
            }
        }
    }

    private fun sanitizeForFlutter(value: Any?): Any? {
        return when (value) {
            null -> null
            is Unit -> null
            is String, is Boolean, is Number -> value
            is Map<*, *> -> value.entries.mapNotNull { entry ->
                val key = entry.key?.toString() ?: return@mapNotNull null
                key to sanitizeForFlutter(entry.value)
            }.toMap()
            is List<*> -> value.map { sanitizeForFlutter(it) }
            is Set<*> -> value.map { sanitizeForFlutter(it) }
            is Float -> if (value.isFinite()) value.toDouble() else null
            is Double -> if (value.isFinite()) value else null
            else -> value.toString()
        }
    }

    private fun getAvailableSensors(): Map<String, Boolean> {
        val sensorManager = getSystemService(Context.SENSOR_SERVICE) as SensorManager
        return mapOf(
            "accelerometer" to  (sensorManager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER) != null),
            "gyroscope" to (sensorManager.getDefaultSensor(Sensor.TYPE_GYROSCOPE) != null),
            "magnetometer" to (sensorManager.getDefaultSensor(Sensor.TYPE_MAGNETIC_FIELD) != null),
            "barometer" to (sensorManager.getDefaultSensor(Sensor.TYPE_PRESSURE) != null),
        )
    }

    private fun startMockGpx(call: MethodCall, result: MethodChannel.Result) {
        if ((applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) == 0) {
            result.error("MOCK_DISABLED", "GPX replay is only available in debug builds.", null)
            return
        }
        val model = ActivityModel.values().firstOrNull { it.name == call.argument<String>("activityModel") }
        if (model == null) {
            result.error("MOCK_PROFILE", "A valid activity model is required.", null)
            return
        }
        val asset = call.argument<String>("asset")
        val gpx = call.argument<ByteArray>("gpx")
        if ((gpx == null && asset !in setOf("track1.gpx", "track2.gpx")) ||
            (gpx != null && (asset != null || gpx.size > 16 * 1024 * 1024))
        ) {
            result.error("MOCK_SOURCE", "Select a bundled track or a GPX file up to 16 MiB.", null)
            return
        }
        Thread {
            val data = try {
                val input = gpx?.inputStream() ?: assets.open("flutter_assets/assets/mock/$asset")
                input.use {
                    GPXParser.parseGpx(it)
                }.also { require(it.isNotEmpty()) { "The GPX contains no track or route points." } }
            } catch (error: Exception) {
                mainHandler.post {
                    result.error("MOCK_GPX_FAILED", error.message, null)
                }
                return@Thread
            }
            mainHandler.post { startMockWhenServiceReady(data, model, result, 0) }
        }.start()
    }

    private fun startMockWhenServiceReady(
        data: DoubleArray,
        model: ActivityModel,
        result: MethodChannel.Result,
        attempts: Int
    ) {
        val service = GPSFusionForegroundServiceEnergySaver.instance
        if (service != null) {
            service.startMock(
                data = data,
                model = model,
                intervalMs = 0,
                firstFixDelayMs = 500,
                posNoiseMeters = 0.0,
                altNoiseMeters = 0.0,
                onDone = { result.success(data.size / 4) }
            )
            return
        }

        if (attempts == 0) {
            try {
                val intent = Intent(this, GPSFusionForegroundServiceEnergySaver::class.java)
                    .putExtra("mockOnly", true)
                ContextCompat.startForegroundService(this, intent)
            } catch (error: Exception) {
                result.error("MOCK_SERVICE_FAILED", error.message, null)
                return
            }
        }
        if (attempts >= 100) {
            result.error("MOCK_SERVICE_TIMEOUT", "The GPS service did not start.", null)
            return
        }
        mainHandler.postDelayed(
            { startMockWhenServiceReady(data, model, result, attempts + 1) },
            50
        )
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        handleRouteFileIntent(intent)
        this.context
        satelliteHelper = SatelliteHelper(context)
        // Start/stop control
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getSensorAvailability" -> {
                        result.success(getAvailableSensors())
                    }
                    "getPendingFusionUpdates" -> {
                        result.success(sanitizeForFlutter(GPSFusionForegroundServiceEnergySaver.getPendingFusionUpdates()))
                    }
                    "ackPendingFusionUpdates" -> {
                        val upToId = call.argument<Number>("upToId")?.toLong()
                        if (upToId == null) {
                            result.error("INVALID_ID", "upToId is required", null)
                        } else {
                            GPSFusionForegroundServiceEnergySaver.acknowledgePendingFusionUpdates(upToId)
                            result.success(null)
                        }
                    }
                    "ackAllPendingFusionUpdates" -> {
                        GPSFusionForegroundServiceEnergySaver.acknowledgeAllPendingFusionUpdates()
                    }
                    "startTracking" -> {
                        val intent = Intent(this, GPSFusionForegroundServiceEnergySaver::class.java)
                        intent.putExtra("energySaving", false);
                        call.argument<String>("activityModel")?.let { intent.putExtra("activityModel", it) }
                        ContextCompat.startForegroundService(this, intent)
                        satelliteHelper.startListening()
                        result.success(null)
                    }
                    "startTrackingEnergySaving" -> {
                        val intent = Intent(this, GPSFusionForegroundServiceEnergySaver::class.java)
                        intent.putExtra("energySaving", true);
                        call.argument<String>("activityModel")?.let { intent.putExtra("activityModel", it) }
                        ContextCompat.startForegroundService(this, intent)
                        satelliteHelper.startListening()
                        result.success(null)
                    }
                    "stopTrackingEnergySaving" -> {
                        GPSFusionForegroundServiceEnergySaver.listener = null
                        stopService(Intent(this, GPSFusionForegroundServiceEnergySaver::class.java))
                        satelliteHelper.stopListening()
                        result.success(null)
                    }
                    "stopTracking" -> {
                        GPSFusionForegroundServiceEnergySaver.listener = null
                        stopService(Intent(this, GPSFusionForegroundServiceEnergySaver::class.java))
                        satelliteHelper.stopListening()
                        result.success(null)
                    }
                    "isIgnoringBatteryOptimizations" -> {
                        result.success(isIgnoringBatteryOptimizations())
                    }
                    "requestIgnoreBatteryOptimizations" -> {
                        requestIgnoreBatteryOptimizations()
                        result.success(null)
                    }
                    "openBatteryOptimizationSettings" -> {
                        val settingsIntent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                            data = Uri.parse("package:$packageName")
                        }
                        startActivity(settingsIntent)
                        result.success(null)
                    }
                    "setMovementStyle" -> {
                        when (call.argument<Number>("activityType")?.toInt()) {
                            1 -> MovementCalculator.getInstance().activityType = ActivityType.Walking
                            2 -> MovementCalculator.getInstance().activityType = ActivityType.Running
                            3 -> MovementCalculator.getInstance().activityType = ActivityType.Hiking
                            4 -> MovementCalculator.getInstance().activityType = ActivityType.Climbing
                            5 -> MovementCalculator.getInstance().activityType = ActivityType.Cycling
                            6 -> MovementCalculator.getInstance().activityType = ActivityType.Mtb
                        }
                    }
                    "startMockGpx" -> {
                        startMockGpx(call, result)
                    }
                    "stopMockPlayback" -> {
                        GPSFusionForegroundServiceEnergySaver.instance?.stopMock()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        // Continuous fused updates
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    fusionEventSink = events
                    attachFusionListener()
                }

                override fun onCancel(arguments: Any?) {
                    fusionEventSink = null
                    GPSFusionForegroundServiceEnergySaver.listener = null
                }
            })

        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            ROUTE_FILE_EVENT_CHANNEL
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                routeFileEventSink = events
                val pending = pendingRouteFiles.toList()
                pendingRouteFiles.clear()
                pending.forEach(::deliverRouteFile)
            }

            override fun onCancel(arguments: Any?) {
                routeFileEventSink = null
            }
        })
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleRouteFileIntent(intent)
    }

    override fun onPause() {
        GPSFusionForegroundServiceEnergySaver.listener = null
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        attachFusionListener()
    }

    private fun isIgnoringBatteryOptimizations(): Boolean {
        val powerManager = getSystemService(POWER_SERVICE) as PowerManager
        // Below Android 6 (M), Doze/App Standby don't exist — nothing to ignore.
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            powerManager.isIgnoringBatteryOptimizations(packageName)
        } else {
            true
        }
    }

    private fun requestIgnoreBatteryOptimizations() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        if (isIgnoringBatteryOptimizations()) return // already exempt, nothing to do

        val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
            data = Uri.parse("package:$packageName")
        }
        startActivity(intent)
    }


}