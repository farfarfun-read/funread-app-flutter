package com.farfarfun.funread.base

import android.view.View
import androidx.fragment.app.FragmentActivity
import androidx.recyclerview.widget.RecyclerView
import com.farfarfun.funread.R
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.ui.widget.code.funReadPattern
import com.farfarfun.funread.ui.widget.code.jsPattern
import com.farfarfun.funread.ui.widget.code.jsonPattern
import com.farfarfun.funread.ui.widget.code.operationPattern
import com.farfarfun.funread.ui.widget.code.wrapPattern
import com.farfarfun.funread.ui.widget.text.EditEntity
import com.farfarfun.funread.utils.isTrue
import io.flutter.plugin.common.MethodCall

open class SourceFields : ReaderPane("sourceFields") {
    companion object {
        fun attach(activity: FragmentActivity, recycler: RecyclerView): SourceFields {
            recycler.visibility = View.GONE
            val manager = activity.supportFragmentManager
            return manager.findFragmentById(R.id.source_fields) as? SourceFields ?: SourceFields().also {
                manager.beginTransaction().add(R.id.source_fields, it).commitNow()
            }
        }
    }

    private var revision = 0
    private var ready = false
    private var previous = emptyList<EditEntity>()
    var focusedKey: String? = null
        private set

    var editEntities = arrayListOf<EditEntity>()
        set(value) {
            // An IME update queued just before a tab tap still belongs to the previous fields.
            previous = field.toList()
            field = value
            revision++
            focusedKey = null
            if (ready) channel.invokeMethod("fields", snapshot())
        }

    override fun shouldAttachEngineToActivity() = true
    override val labels = emptyMap<String, Int>()
    override fun settings(): Map<String, Any> = mapOf(
        "maxLines" to AppConfig.sourceEditMaxLine,
        "syntax" to listOf(
            funReadPattern to R.color.md_orange_900,
            jsonPattern to R.color.md_blue_800,
            wrapPattern to R.color.md_blue_grey_500,
            operationPattern to R.color.md_orange_900,
            jsPattern to R.color.md_light_blue_600
        ).map { (pattern, color) ->
            val syntax = when (pattern) {
                funReadPattern -> "rule"
                jsonPattern -> "json"
                else -> "js"
            }
            listOf(pattern.pattern(), syntax, requireContext().getColor(color))
        }
    )

    private fun snapshot() = mapOf(
        "revision" to revision,
        "fields" to editEntities.map { entity ->
            mapOf(
                "key" to entity.key,
                "hint" to entity.hint,
                "value" to if (entity.viewType == EditEntity.ViewType.checkBox) entity.value.isTrue()
                    else entity.value.orEmpty()
            )
        }
    )

    fun insert(text: String) {
        if (ready) channel.invokeMethod("insert", text)
    }

    override suspend fun handle(call: MethodCall): Any? {
        if (call.method == "ready") {
            ready = true
            return snapshot()
        }
        val rows = when (call.argument<Int>("revision")) {
            revision -> editEntities
            revision - 1 -> previous
            else -> return null
        }
        val index = requireNotNull(call.argument<Int>("index"))
        val row = rows.getOrNull(index)
        when (call.method) {
            "focus" -> if (rows === editEntities) focusedKey = row?.key
            "change" -> if (row != null) row.value = requireNotNull(call.argument<String>("value"))
            else -> error("Unknown source field action")
        }
        return null
    }
}
