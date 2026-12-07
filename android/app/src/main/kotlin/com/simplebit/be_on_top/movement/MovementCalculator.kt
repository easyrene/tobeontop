package com.simplebit.be_on_top.movement

import android.location.Location
import kotlin.math.sqrt
import kotlin.math.PI
import kotlin.math.abs

enum class ActivityType {
    Walking,
    Running,
    Hiking,
    Climbing,
    Cycling,
    Mtb,
}

data class Statistics (
    var maxSpeed: Double = 0.0,
    var avgSpeed: Double = 0.0,
    var minSpeed: Double = 0.0,
    var highestPoint: Double = 0.0,
    var lowestPoint: Double = 0.0,
    var totalAscent: Double = 0.0,
    var totalDescent: Double = 0.0,
    var totalDistance: Double = 0.0,
    var calculatedDistance: Double = 0.0
)

data class MovementResult(
    val distance: Double,
    val ascent: Double,
    val descent: Double,
    val wasFiltered: Boolean
)



class MovementCalculator {

    private val MIN_HORIZONTAL_MOVEMENT_METERS = 2.0
    private val MIN_ALTITUDE_CHANGE_METERS = 1.0

    var activityType: ActivityType = ActivityType.Walking
    var statistic: Statistics = Statistics()

    companion object {

        @Volatile
        private var instance: MovementCalculator? = null

        fun getInstance() =
            instance ?: synchronized(this) {
                instance ?: MovementCalculator().also { instance = it }
            }
    }


    fun clearStatistic() {
        statistic = Statistics()
    }

    fun calculateActualRouteStatistics(
        lat: Double, lon: Double, alt: Double,
        oLat: Double?, oLon: Double?, oAlt: Double?
    ): Statistics {

        return statistic
    }


    fun distance3D(
        lat1: Double,
        lon1: Double,
        alt1: Double,
        lat2: Double,
        lon2: Double,
        alt2: Double
    ): Double {
        val results = FloatArray(1)
        Location.distanceBetween(lat1, lon1, lat2, lon2, results)

        val horizontal = results[0].toDouble()
        val verticalDiff = alt2 - alt1

        return sqrt(horizontal * horizontal + verticalDiff * verticalDiff)
    }

    fun toRadians(degrees: Double): Double {
        return degrees * (PI / 180);
    }

    fun filteredMovement(
        lat1: Double,
        lon1: Double,
        alt1: Double,
        lat2: Double,
        lon2: Double,
        alt2: Double
    ): MovementResult {
        val results = FloatArray(1)
        Location.distanceBetween(lat1, lon1, lat2, lon2, results)
        val horizontal = results[0].toDouble()
        val rawAltDiff = alt2 - alt1

        // Ignore horizontal movement below the noise floor
        val filteredHorizontal =
            if (horizontal >= MIN_HORIZONTAL_MOVEMENT_METERS) horizontal else 0.0

        // Ignore altitude changes below the noise floor
        val filteredAltDiff =
            if (abs(rawAltDiff) >= MIN_ALTITUDE_CHANGE_METERS) rawAltDiff else 0.0

        val distance = if (filteredHorizontal > 0) {
            sqrt(filteredHorizontal * filteredHorizontal + filteredAltDiff * filteredAltDiff)
        } else {
            0.0
        }

        return MovementResult(
            distance = distance,
            ascent = if (filteredAltDiff > 0) filteredAltDiff else 0.0,
            descent = if (filteredAltDiff < 0) abs(filteredAltDiff) else 0.0,
            wasFiltered = horizontal < MIN_HORIZONTAL_MOVEMENT_METERS &&
                    abs(rawAltDiff) < MIN_ALTITUDE_CHANGE_METERS
        )
    }

}