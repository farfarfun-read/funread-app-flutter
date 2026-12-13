package com.farfarfun.funread.base

import android.content.Context
import androidx.annotation.XmlRes
import org.xmlpull.v1.XmlPullParser

internal fun Context.preferenceRows(@XmlRes resource: Int): List<Map<String, Any?>> {
    // Read the original order, localized labels and vector drawables without inflating preferences.
    val rows = mutableListOf<Map<String, Any?>>()
    val android = "http://schemas.android.com/apk/res/android"
    resources.getXml(resource).use { xml ->
        while (xml.next() != XmlPullParser.END_DOCUMENT) {
            if (xml.eventType != XmlPullParser.START_TAG || xml.depth == 1) continue
            val summary = xml.getAttributeResourceValue(android, "summary", 0)
            val icon = xml.getAttributeResourceValue(android, "icon", 0)
            val category = xml.name.endsWith("PreferenceCategory")
            rows.add(mapOf(
                "key" to if (category) null else xml.getAttributeValue(android, "key"),
                "title" to getString(xml.getAttributeResourceValue(android, "title", 0)),
                "description" to if (summary == 0) null else getString(summary),
                "icon" to if (icon == 0) null else drawableBytes(icon)
            ))
        }
    }
    return rows
}
