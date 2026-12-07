package com.simplebit.be_on_top

import kotlin.math.sqrt

/**
 * Detects whether the device is moving or stationary from accelerometer
 * samples, with hysteresis to avoid flapping: any sample above the moving
 * threshold immediately marks movement, but returning to "stationary"
 * requires staying below threshold for [stationaryDurationMs] continuously.
 *
 * Feed it every accelerometer sample via [onAccelerometerSample]. Use
 * [isMoving] to gate GPS requests, predict() calls, etc. — pausing both
 * while stationary is the main battery win.
 */
class MovementDetector(
    private val movingThreshold: Double = 0.5,       // m/s^2 magnitude — tune to your IMU's noise floor
    private val stationaryDurationMs: Long = 30_000L, // how long below threshold before declaring "stopped"
    private val listener: MovementListener? = null
) {
    interface MovementListener {
        fun onMovementStarted()
        fun onMovementStopped()
    }

    var isMoving: Boolean = true
        private set

    private var lastAboveThresholdNs: Long = 0L
    private var initialized = false

    /**
     * @param x, y, z linear acceleration (gravity-compensated), m/s^2
     * @param timestampNs sensor event timestamp (nanoseconds, same clock as SensorEvent.timestamp)
     */
    fun onAccelerometerSample(x: Double, y: Double, z: Double, timestampNs: Long) {
        val magnitude = sqrt(x * x + y * y + z * z)

        if (!initialized) {
            lastAboveThresholdNs = timestampNs
            initialized = true
        }

        if (magnitude > movingThreshold) {
            lastAboveThresholdNs = timestampNs
            if (!isMoving) {
                isMoving = true
                listener?.onMovementStarted()
            }
        } else if (isMoving) {
            val stillMs = (timestampNs - lastAboveThresholdNs) / 1_000_000L
            if (stillMs >= stationaryDurationMs) {
                isMoving = false
                listener?.onMovementStopped()
            }
        }
    }

    /** Resets to the "moving" state — call when tracking (re)starts so it doesn't pause immediately. */
    fun reset() {
        isMoving = true
        initialized = false
    }
}