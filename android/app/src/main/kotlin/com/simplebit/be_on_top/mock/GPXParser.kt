package com.simplebit.be_on_top.mock

import android.util.Xml
import org.xmlpull.v1.XmlPullParser
import java.io.InputStream
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.TimeZone

class GPXParser {
    companion object {
        private const val FALLBACK_INTERVAL_MS = 1000.0
        private val gpxTime = Regex(
            """(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})(?:\.(\d+))?(Z|[+-]\d{2}:\d{2})?"""
        )

        internal fun parseTimeMillis(text: String): Long? {
            val match = gpxTime.matchEntire(text.trim()) ?: return null
            val (seconds, fraction, zone) = match.destructured
            val millis = fraction.take(3).padEnd(3, '0')
            val offset = if (zone.isEmpty() || zone == "Z") "+0000" else zone.replace(":", "")
            val format = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSSZ", Locale.ROOT)
            format.isLenient = false
            format.timeZone = TimeZone.getTimeZone("UTC")
            return try {
                format.parse("$seconds.$millis$offset")?.time
            } catch (_: java.text.ParseException) {
                null
            }
        }

        fun parseGpx(input: InputStream?): DoubleArray {
            val out = ArrayList<Double>()
            val parser = Xml.newPullParser()
            parser.setInput(input, null)

            var inPoint = false
            var lat = 0.0
            var lon = 0.0
            var ele = Double.NaN
            var timeMs: Long? = null
            var prevTimeMs: Long? = null
            var first = true

            var ev = parser.eventType
            while (ev != XmlPullParser.END_DOCUMENT) {
                if (ev == XmlPullParser.START_TAG) {
                    when (parser.name) {
                        "trkpt", "rtept" -> {
                            inPoint = true
                            lat = parser.getAttributeValue(null, "lat").toDouble()
                            lon = parser.getAttributeValue(null, "lon").toDouble()
                            ele = Double.NaN
                            timeMs = null
                        }

                        "ele" -> if (inPoint) ele = parser.nextText().trim().toDoubleOrNull() ?: Double.NaN
                        "time" -> if (inPoint) {
                            timeMs = parseTimeMillis(parser.nextText())
                        }
                    }
                } else if (ev == XmlPullParser.END_TAG &&
                    (parser.name == "trkpt" || parser.name == "rtept")
                ) {
                    val dt = when {
                        first -> 0.0
                        timeMs != null && prevTimeMs != null && timeMs > prevTimeMs ->
                            (timeMs - prevTimeMs).toDouble()

                        else -> FALLBACK_INTERVAL_MS
                    }
                    out.add(lat); out.add(lon); out.add(ele); out.add(dt)
                    prevTimeMs = timeMs
                    first = false
                    inPoint = false
                }
                ev = parser.next()
            }
            return out.toDoubleArray()
        }
    }
}