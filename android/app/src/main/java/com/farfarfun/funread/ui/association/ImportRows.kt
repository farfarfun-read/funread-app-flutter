package com.farfarfun.funread.ui.association

import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderListDialog
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.help.config.AppConfig
import io.flutter.plugin.common.MethodCall
import kotlin.math.ceil

abstract class ImportRows : ReaderListDialog(fullWidth = true, height = 172) {
    override fun panel() = Panel()

    internal fun render(index: Int?) {
        val host = this as ImportDialog<*, *>
        val extent = ceil(36 + 16 * resources.configuration.fontScale).toInt().coerceAtLeast(52)
        val count = host.model.rows.size.coerceAtLeast(1).coerceAtMost(100)
        val extra = if (host.message != null) 80 else 0
        resize(112 + count * extent + extra)
        val child = childFragmentManager.findFragmentById(R.id.dialog_flutter_content) as? Panel
        child?.refresh(index)
    }

    class Panel : ReaderPane("importRows") {
        private val host get() = requireParentFragment() as ImportDialog<*, *>
        private var ready = false
        private var revision = 0
        override fun shouldAttachEngineToActivity() = false
        override val labels get() = mapOf(
            "title" to host.title, "open" to R.string.open, "more" to R.string.more_menu,
            "new" to R.string.select_new_source, "updated" to R.string.select_update_source,
            "name" to R.string.keep_original_name, "keepGroup" to R.string.keep_group,
            "enabled" to R.string.keep_enable
        )

        private fun row(index: Int) = host.model.rows[index].let { listOf(it.name, it.state, it.selected) }

        private fun snapshot(index: Int?) = buildMap<String, Any> {
            put("revision", ++revision)
            put("count", host.countLabel)
            put("busy", host.model.busy)
            host.message?.let { put("error", it) }
            if (host.rules.groups != null) put("group", host.groupLabel)
            if (host.source) {
                put("book", host.book)
                put("name", AppConfig.importKeepName)
                put("keepGroup", AppConfig.importKeepGroup)
                put("enabled", AppConfig.importKeepEnable)
            }
            if (index == null) put("rows", List(host.model.rows.size, ::row))
            else {
                put("index", index)
                put("row", row(index))
            }
        }

        internal fun refresh(index: Int?) {
            if (ready && isAdded && flutterEngine != null) channel.invokeMethod("changed", snapshot(index))
        }

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "ready" -> {
                    ready = true
                    return snapshot(null)
                }
                "toggle" -> host.toggle(call.arguments as Int)
                "open" -> host.open(call.arguments as Int)
                "menu" -> if (call.arguments == true) capturePickerBack(host.dialog) else releasePickerBack()
                else -> host.action(call.method)
            }
            return null
        }
    }
}
