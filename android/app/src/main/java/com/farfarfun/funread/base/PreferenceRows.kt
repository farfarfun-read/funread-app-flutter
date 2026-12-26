package com.farfarfun.funread.base

import android.content.Context
import android.graphics.Color
import androidx.annotation.XmlRes
import com.farfarfun.funread.utils.defaultSharedPreferences
import org.xmlpull.v1.XmlPullParser

internal class Setting(
    val kind: String, val key: String?, val title: String, val summary: String?,
    val icon: Int, val dependency: String?, val values: List<String>, val entries: List<String>
) {
    fun row(context: Context) = mutableMapOf<String, Any?>(
        "key" to key, "title" to title, "description" to summary,
        "icon" to if (icon == 0) null else context.drawableBytes(icon)
    )
}

internal fun Context.settingsLayout(@XmlRes resource: Int, installDefaults: Boolean = true): List<Setting> = buildList {
    val ns = "http://schemas.android.com/apk/res/android"
    val prefs = defaultSharedPreferences
    val defaults = prefs.edit()
    resources.getXml(resource).use { xml ->
        fun id(attr: String) = xml.getAttributeResourceValue(ns, attr, 0)
        fun text(attr: String) = if (id(attr) == 0) xml.getAttributeValue(ns, attr) else getString(id(attr))
        fun strings(attr: String) = if (id(attr) == 0) emptyList() else resources.getStringArray(id(attr)).toList()
        while (xml.next() != XmlPullParser.END_DOCUMENT) {
            if (xml.eventType != XmlPullParser.START_TAG || xml.depth == 1) continue
            val kind = xml.name
            val key = if (kind == "group") null else requireNotNull(text("key"))
            val values = strings("entryValues")
            val entries = strings("entries")
            check(values.size == entries.size)
            if (installDefaults && key != null && !prefs.contains(key)) {
                when (kind) {
                    "toggle" -> defaults.putBoolean(key, xml.getAttributeBooleanValue(ns, "defaultValue", false))
                    "choice", "icons" -> defaults.putString(key, text("defaultValue"))
                    "color" -> defaults.putInt(key, getColor(id("defaultValue")) or Color.BLACK)
                }
            }
            add(Setting(kind, key, text("title").orEmpty(), text("summary"), id("icon"), text("dependency"),
                values, entries))
        }
    }
    defaults.apply()
}

internal fun Context.preferenceRows(@XmlRes resource: Int) = settingsLayout(resource, installDefaults = false).map { it.row(this) }
