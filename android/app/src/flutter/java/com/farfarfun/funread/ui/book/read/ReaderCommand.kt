package com.farfarfun.funread.ui.book.read

import android.content.Context
import org.xmlpull.v1.XmlPullParser

internal data class ReaderCommand(
    val id: Int, val title: String, val group: Int = 0, val visible: Boolean = true,
    val checked: Boolean? = null, val children: List<ReaderCommand> = emptyList()
) {
    fun data(): Map<String, Any> = buildMap {
        put("id", id)
        put("title", title)
        checked?.let { put("checked", it) }
        if (children.isNotEmpty()) put("children", children.map { it.data() })
    }
}

// Share the localized labels and order with the compatibility build.
internal fun Context.commands(resource: Int): List<ReaderCommand> = buildList {
    val ns = "http://schemas.android.com/apk/res/android"
    resources.getXml(resource).use { xml ->
        var group = 0
        while (xml.next() != XmlPullParser.END_DOCUMENT) {
            if (xml.eventType == XmlPullParser.END_TAG && xml.name == "group") group = 0
            if (xml.eventType != XmlPullParser.START_TAG) continue
            val id = xml.getAttributeResourceValue(ns, "id", 0)
            when (xml.name) {
                "group" -> group = id
                "item" -> if (xml.getAttributeBooleanValue(ns, "enabled", true)) {
                    val title = getString(xml.getAttributeResourceValue(ns, "title", 0))
                    add(ReaderCommand(id, title, group, xml.getAttributeBooleanValue(ns, "visible", true)))
                }
            }
        }
    }
}
