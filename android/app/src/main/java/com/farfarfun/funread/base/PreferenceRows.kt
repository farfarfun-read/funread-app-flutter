package com.farfarfun.funread.base

import android.content.Context
import android.content.SharedPreferences
import android.graphics.Color
import android.os.Build
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.defaultSharedPreferences
import org.json.JSONArray
import org.json.JSONObject

private fun Context.resource(ref: String): Int {
    val id = resources.getIdentifier(ref.removePrefix("@"), null, packageName)
    check(id != 0) { "Missing preference resource $ref" }
    return id
}

private fun Context.label(ref: String) = if (ref.startsWith('@')) getString(resource(ref)) else ref

internal class Setting(context: Context, private val page: String, private val spec: JSONObject) {
    val kind = spec.getString("kind")
    val key = spec.opt("key") as? String
    val title = context.label(spec.getString("title"))
    val summary = (spec.opt("summary") as? String)?.let(context::label)
    private val icon = (spec.opt("icon") as? String)?.let(context::resource)
    val entries = (spec.opt("entries") as? String)?.let {
        context.resources.getStringArray(context.resource(it)).toList()
    }.orEmpty()
    val values = spec.optJSONArray("values")?.let { items -> List(items.length()) { items.getString(it) } }.orEmpty()
    val initial get() = spec.opt("initial")
    val redrawCover get() = spec.optBoolean("redrawCover")

    init {
        check(values.size == entries.size) { "Invalid preference choices for $key" }
    }

    fun enabled(prefs: SharedPreferences): Boolean {
        val dependency = spec.opt("dependency") as? String ?: return true
        return when (val gate = spec.get("gate")) {
            is Boolean -> prefs.getBoolean(dependency, gate)
            else -> !prefs.getString(dependency, null).isNullOrEmpty()
        }
    }

    fun row(context: Context): MutableMap<String, Any?> {
        val row = mutableMapOf<String, Any?>(
            "key" to key, "title" to title, "description" to summary, "icon" to icon?.let { context.drawableBytes(it) }
        )
        if (key == null) return row
        val prefs = context.defaultSharedPreferences
        row["enabled"] = enabled(prefs)
        when (kind) {
            "toggle" -> row["checked"] = prefs.getBoolean(key, initial == true)
            "choice" -> row["entry"] = entries.getOrNull(values.indexOf(prefs.getString(key, null)))
            "color" -> row["color"] = prefs.getInt(key, 0)
        }
        return row
    }

    fun accepts(action: String, choice: String = "") =
        key != null && NativeCore.settingAllowed(page, Build.VERSION.SDK_INT, key, action, choice)

    fun change(prefs: SharedPreferences, action: String, value: Any? = null) {
        if (!enabled(prefs)) return
        val name = requireNotNull(key)
        require(accepts(action, if (action == "choose") value as String else ""))
        val edit = prefs.edit()
        when (action) {
            "toggle" -> edit.putBoolean(name, value as Boolean)
            "choose" -> edit.putString(name, value as String)
            "delete" -> {
                edit.remove(name)
                val reset = spec.getJSONObject("reset")
                for (option in reset.keys()) edit.putBoolean(option, reset.getBoolean(option))
            }
            else -> error("Unsupported preference change")
        }
        edit.apply()
    }
}

internal fun Context.settingsLayout(page: String): List<Setting> {
    val rows = JSONArray(checkNotNull(NativeCore.settingsLayout(page, Build.VERSION.SDK_INT)))
    val items = List(rows.length()) { Setting(this, page, rows.getJSONObject(it)) }
    val prefs = defaultSharedPreferences
    val defaults = prefs.edit()
    for (item in items) {
        val key = item.key ?: continue
        if (prefs.contains(key)) continue
        when (val value = item.initial) {
            is Boolean -> defaults.putBoolean(key, value)
            is String -> if (item.kind == "color") defaults.putInt(key, getColor(resource(value)) or Color.BLACK)
                else defaults.putString(key, value)
        }
    }
    defaults.apply()
    return items
}
