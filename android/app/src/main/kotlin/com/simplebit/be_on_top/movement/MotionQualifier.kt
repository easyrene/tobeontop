package com.simplebit.be_on_top.movement

enum class MotionProfile {
    STILL,
    WALKING,
    RUNNING,
    BIKING,
    VEHICLE,
    UNKNOWN
}

class MotionQualifier {
    fun classify(accelStdDev: Double, gpsSpeedMs: Double): MotionProfile = when {
        gpsSpeedMs < 0.3 && accelStdDev < 0.15 -> MotionProfile.STILL
        gpsSpeedMs in 0.3..2.5 && accelStdDev in 0.3..1.5 -> MotionProfile.WALKING
        gpsSpeedMs in 2.5..6.0 && accelStdDev > 1.0 -> MotionProfile.RUNNING
        gpsSpeedMs in 2.5..8.5 && accelStdDev in 0.4..1.2 -> MotionProfile.BIKING
        gpsSpeedMs > 4.0 && accelStdDev < 0.3 -> MotionProfile.VEHICLE
        else -> MotionProfile.UNKNOWN
    }
}