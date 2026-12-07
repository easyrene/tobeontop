package com.simplebit.be_on_top.location

import kotlin.math.*

// Hinweis: Das ursprüngliche externe Gating (GpsInnovationGate) wurde entfernt — das Gating
// läuft jetzt direkt in GPSImuFusionFilter.correctWithGps() gegen die echte Kovarianzmatrix P
// (siehe GpsCorrectionResult dort). Diese Datei enthält nur noch das Trail-Snapping, das davon
// unabhängig ist (rein für die Kartendarstellung, beeinflusst den Kalman-Zustand nicht).

data class LatLon(val lat: Double, val lon: Double)

/**
 * Weiches Snapping der gefilterten Position auf eine Referenzlinie (BRouter-Route,
 * kuratierter Klettersteig-Track o.ä.). Rein additiv für die Kartendarstellung –
 * beeinflusst NICHT den Kalman-Zustand selbst.
 */
object TrailSnapper {

    fun snap(
        position: LatLon,
        headingRad: Double,
        trail: List<LatLon>,
        maxSnapDistanceM: Double = 18.0,
        snapStrength: Double = 0.5,
        maxHeadingDiffRad: Double = Math.toRadians(70.0)
    ): LatLon? {
        if (trail.size < 2) return null

        val proj = LocalProjection(position.lat, position.lon)
        val p = doubleArrayOf(0.0, 0.0) // Ursprung der lokalen Ebene ist per Definition die Position selbst

        var bestDist = Double.MAX_VALUE
        var bestPoint: DoubleArray? = null
        var bestSegHeading = 0.0

        for (i in 0 until trail.size - 1) {
            val a = proj.toLocal(trail[i].lat, trail[i].lon)
            val b = proj.toLocal(trail[i + 1].lat, trail[i + 1].lon)
            val abx = b[0] - a[0]; val aby = b[1] - a[1]
            val segLenSq = abx * abx + aby * aby
            if (segLenSq < 1e-6) continue

            val t = (((p[0] - a[0]) * abx + (p[1] - a[1]) * aby) / segLenSq).coerceIn(0.0, 1.0)
            val closest = doubleArrayOf(a[0] + t * abx, a[1] + t * aby)
            val dist = hypot(p[0] - closest[0], p[1] - closest[1])

            if (dist < bestDist) {
                bestDist = dist
                bestPoint = closest
                bestSegHeading = atan2(abx, aby)
            }
        }

        val closest = bestPoint ?: return null
        if (bestDist > maxSnapDistanceM) return null

        var headingDiff = abs(headingRad - bestSegHeading) % (2 * PI)
        if (headingDiff > PI) headingDiff = 2 * PI - headingDiff
        val alignsForward = headingDiff <= maxHeadingDiffRad
        val alignsBackward = abs(PI - headingDiff) <= maxHeadingDiffRad
        if (!alignsForward && !alignsBackward) return null

        val proximityFactor = 1.0 - (bestDist / maxSnapDistanceM)
        val effectiveStrength = (snapStrength * proximityFactor).coerceIn(0.0, snapStrength)

        val blendedEast = closest[0] * effectiveStrength
        val blendedNorth = closest[1] * effectiveStrength

        return proj.toLatLon(blendedEast, blendedNorth)
    }
}

private class LocalProjection(private val originLat: Double, private val originLon: Double) {
    private val cosLat = cos(Math.toRadians(originLat))
    private val earthRadius = 6_371_000.0

    fun toLocal(lat: Double, lon: Double): DoubleArray {
        val east = Math.toRadians(lon - originLon) * earthRadius * cosLat
        val north = Math.toRadians(lat - originLat) * earthRadius
        return doubleArrayOf(east, north)
    }

    fun toLatLon(east: Double, north: Double): LatLon {
        val lat = originLat + Math.toDegrees(north / earthRadius)
        val lon = originLon + Math.toDegrees(east / (earthRadius * cosLat))
        return LatLon(lat, lon)
    }
}