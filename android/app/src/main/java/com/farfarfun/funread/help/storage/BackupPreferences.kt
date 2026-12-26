package com.farfarfun.funread.help.storage

import com.farfarfun.funread.appCtx
import android.content.SharedPreferences
import android.util.Xml
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.utils.defaultSharedPreferences
import org.xmlpull.v1.XmlPullParser
import java.io.File

// Keep the SharedPreferences wire format without redirecting the application's preferences directory.
internal fun File.exportPreferences(policy: BackupPolicy, aes: BackupAES) {
    outputStream().buffered().use { stream ->
        val xml = Xml.newSerializer()
        xml.setOutput(stream, "UTF-8")
        xml.startDocument("UTF-8", true)
        xml.startTag(null, "map")
        for ((key, value) in appCtx.defaultSharedPreferences.all) {
            if (!policy.includes(key)) continue
            val type = when (value) {
                is String -> "string"
                is Boolean -> "boolean"
                is Long -> "long"
                is Int -> "int"
                is Float -> "float"
                else -> continue
            }
            xml.startTag(null, type).attribute(null, "name", key)
            when {
                key == PreferKey.webDavPassword -> xml.text(aes.encryptBase64(value.toString()))
                value is String -> xml.text(value)
                else -> xml.attribute(null, "value", value.toString())
            }
            xml.endTag(null, type)
        }
        xml.endTag(null, "map")
        xml.endDocument()
    }
}

internal fun File.readPreferences(policy: BackupPolicy, aes: BackupAES): SharedPreferences.Editor {
    val prefs = appCtx.defaultSharedPreferences
    val old = prefs.all
    val changes = prefs.edit()
    if (!isFile) return changes
    inputStream().buffered().use { stream ->
        val parser = Xml.newPullParser()
        parser.setInput(stream, "UTF-8")
        parser.nextTag()
        parser.require(XmlPullParser.START_TAG, null, "map")
        while (parser.nextTag() == XmlPullParser.START_TAG) {
            val key = requireNotNull(parser.getAttributeValue(null, "name"))
            val type = parser.name
            val value: Any = if (type == "string") parser.nextText() else {
                val raw = requireNotNull(parser.getAttributeValue(null, "value"))
                parser.nextTag()
                when (type) {
                    "int" -> raw.toInt()
                    "boolean" -> raw.toBooleanStrict()
                    "float" -> raw.toFloat().also { require(it.isFinite()) }
                    "long" -> raw.toLong()
                    else -> error("无效的配置类型 $type")
                }
            }
            parser.require(XmlPullParser.END_TAG, null, type)
            if (!policy.includes(key)) continue
            require(old[key] == null || old[key]?.javaClass == value.javaClass) { "配置类型错误 $key" }
            when {
                key == PreferKey.webDavPassword -> {
                    require(value is String)
                    val password = if (value.startsWith("v2:")) aes.decryptStr(value) else {
                        runCatching { aes.decryptStr(value) }.getOrNull()
                            ?: if ((old[key] as? String).isNullOrBlank()) value else continue
                    }
                    changes.putString(key, password)
                }
                value is String -> changes.putString(key, value)
                value is Int -> changes.putInt(key, value)
                value is Boolean -> changes.putBoolean(key, value)
                value is Long -> changes.putLong(key, value)
                value is Float -> changes.putFloat(key, value)
            }
        }
        parser.require(XmlPullParser.END_TAG, null, "map")
        while (parser.next() != XmlPullParser.END_DOCUMENT) {
            require(parser.eventType == XmlPullParser.TEXT && parser.isWhitespace)
        }
    }
    return changes
}
