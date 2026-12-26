package com.farfarfun.funread.base

import com.farfarfun.funread.api.SourceOptions
import android.content.Context
import androidx.appcompat.widget.PopupMenu
import androidx.fragment.app.FragmentActivity
import com.farfarfun.funread.R
import com.farfarfun.funread.ui.widget.keyboard.KeyboardPane
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.ui.widget.code.funReadPattern
import com.farfarfun.funread.ui.widget.code.jsPattern
import com.farfarfun.funread.ui.widget.code.jsonPattern
import com.farfarfun.funread.ui.widget.code.operationPattern
import com.farfarfun.funread.ui.widget.code.wrapPattern
import com.farfarfun.funread.ui.widget.text.EditEntity
import com.farfarfun.funread.utils.isTrue
import io.flutter.plugin.common.MethodCall

internal fun Context.sourceSyntax() = listOf(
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
    listOf(pattern.pattern(), syntax, getColor(color))
}

open class SourceFields : KeyboardPane("sourceFields") {
    companion object {
        fun attach(activity: FragmentActivity): SourceFields {
            val manager = activity.supportFragmentManager
            return manager.findFragmentById(R.id.source_fields) as? SourceFields ?: SourceFields().also {
                manager.beginTransaction().add(R.id.source_fields, it).commitNow()
            }
        }
    }

    private val editor get() = if (parentFragment == null) activity as? SourceEditor else null
    private var tab = 0
    internal var options = SourceOptions(true, true, true)
        private set

    internal fun resetOptions(value: SourceOptions) {
        options = value
        tab = 0
    }

    private fun editorMenu(editor: SourceEditor) =
        PopupMenu(requireContext(), requireActivity().window.decorView).apply {
            inflate(R.menu.source_edit)
            editor.prepareEditorMenu(menu)
        }.menu

    private fun editorSettings(editor: SourceEditor) = with(requireContext()) {
        mapOf(
            "title" to getString(if (editor.rssEditor) R.string.rss_source_edit else R.string.edit_book_source),
            "tabs" to sourceTabs(editor.rssEditor),
            "toggles" to listOf(getString(R.string.is_enable),
                getString(if (editor.rssEditor) R.string.single_url else R.string.discovery),
                getString(R.string.auto_save_cookie)),
            "types" to if (editor.rssEditor) emptyList() else resources.getStringArray(R.array.book_type).toList(),
            "typeLabel" to getString(R.string.book_type),
            "save" to R.id.menu_save, "debug" to R.id.menu_debug_source,
            "saveLabel" to getString(R.string.action_save), "debugLabel" to getString(R.string.debug_source),
            "saveIcon" to drawableBytes(R.drawable.ic_save), "debugIcon" to drawableBytes(R.drawable.ic_bug_report),
            "more" to getString(androidx.appcompat.R.string.abc_action_menu_overflow_description)
        )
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
        "syntax" to requireContext().sourceSyntax()
    ) + (editor?.let(::editorSettings) ?: emptyMap())

    private fun snapshot() = mapOf(
        "revision" to revision, "tab" to tab, "type" to options.type,
        "toggles" to listOf(options.enabled, options.explore, options.cookies),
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
            if (editor != null) watchKeys()
            return snapshot()
        }
        editor?.let { host ->
            when (call.method) {
                "keyboardHelp" -> return keyboardHelp()
                "back" -> return requireActivity().finish()
                "menu" -> {
                    val menu = editorMenu(host)
                    return (0 until menu.size()).map { menu.getItem(it) }
                        .filter { it.isVisible && it.itemId != R.id.menu_save && it.itemId != R.id.menu_debug_source }
                        .map { mapOf("id" to it.itemId, "title" to it.title.toString(),
                            "checkable" to it.isCheckable, "checked" to it.isChecked) }
                }
                "item" -> {
                    val item = editorMenu(host).findItem(call.arguments as? Int ?: return null) ?: return null
                    if (item.isVisible && item.isEnabled) (host as BaseActivity<*>).onCompatOptionsItemSelected(item)
                    return null
                }
                "tab" -> {
                    val index = call.arguments as? Int ?: return null
                    if (index != tab && index in requireContext().sourceTabs(host.rssEditor).indices) {
                        tab = index
                        host.selectEditorTab(index)
                    }
                    return null
                }
                "options" -> {
                    if (call.argument<Int>("revision") != revision) return null
                    val type = call.argument<Int>("type") ?: return null
                    if (type !in 0..3 || host.rssEditor && type != 0) return null
                    val values = call.argument<List<Boolean>>("toggles") ?: return null
                    if (values.size == 3) options = SourceOptions(values[0], values[1], values[2], type)
                    return null
                }
            }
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
