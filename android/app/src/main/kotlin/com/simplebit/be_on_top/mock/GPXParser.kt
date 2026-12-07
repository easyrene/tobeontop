package com.simplebit.be_on_top.mock

import android.util.Xml
import org.xmlpull.v1.XmlPullParser
import java.io.InputStream

class GPXParser {
    companion object {

        fun parseGpx(input: InputStream?): DoubleArray {
            val out = ArrayList<Double>()
            val parser = Xml.newPullParser()
            parser.setInput(input, null)

            var inPoint = false
            var lat = 0.0
            var lon = 0.0
            var ele = 0.0
            var timeMs = -1L
            var prevTimeMs = -1L
            var first = true

            var ev = parser.eventType
            while (ev != XmlPullParser.END_DOCUMENT) {
                if (ev == XmlPullParser.START_TAG) {
                    when (parser.name) {
                        "trkpt", "rtept" -> {
                            inPoint = true
                            lat = parser.getAttributeValue(null, "lat").toDouble()
                            lon = parser.getAttributeValue(null, "lon").toDouble()
                            ele = 0.0
                            timeMs = -1L
                        }

                        "ele" -> if (inPoint) ele = parser.nextText().trim().toDoubleOrNull() ?: 0.0
                        "time" -> if (inPoint) {
                            timeMs = 0;
                                /*runCatching {
                                    Instant.parse(parser.nextText().trim()).toEpochMilli()
                                }
                                    .getOrDefault(-1L)*/
                        }
                    }
                } else if (ev == XmlPullParser.END_TAG &&
                    (parser.name == "trkpt" || parser.name == "rtept")
                ) {
                    val dt = when {
                        first -> 0.0
                        timeMs >= 0 && prevTimeMs >= 0 && timeMs > prevTimeMs ->
                            (timeMs - prevTimeMs).toDouble()

                        else -> 1000.0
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