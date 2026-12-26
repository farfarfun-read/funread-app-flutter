package com.farfarfun.funread.ui.book.cache

import androidx.core.content.ContextCompat
import androidx.core.os.bundleOf
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.base.ReaderListDialog
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.help.book.getExportFileName
import com.farfarfun.funread.help.book.tryParesExportFileName
import com.farfarfun.funread.utils.verificationField
import io.flutter.plugin.common.MethodCall
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderChoiceDialog
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.theme.filletBackground
import kotlinx.coroutines.launch

internal fun CacheActivity.alertExportFileName() {
    lifecycleScope.launch {
        ReaderChoiceDialog.edit(
            supportFragmentManager, getString(R.string.export_file_name), AppConfig.bookExportFileName.orEmpty(),
            hint = "file name js", message = "Variable: name, author."
        )?.let { AppConfig.bookExportFileName = it }
    }
}

internal fun CacheActivity.configExportSection(path: String, url: String) {
    ExportSectionDialog().apply {
        arguments = bundleOf("path" to path, "url" to url)
    }.show(supportFragmentManager, "exportSection")
}

class ExportSectionDialog : ReaderListDialog(fullWidth = true, height = 444) {
    override fun onStart() {
        if (!AppConfig.isEInkMode) dialog?.window?.run {
            setBackgroundDrawable(requireContext().filletBackground)
            decorView.clipToOutline = true
        }
        super.onStart()
    }

    override fun panel() = Panel()

    class Panel : ReaderPane("exportSection") {
        private val host get() = requireParentFragment() as ExportSectionDialog
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf(
            "title" to R.string.select_section_export, "all" to R.string.export_all,
            "custom" to R.string.custom_export, "filename" to R.string.export_file_name,
            "size" to R.string.file_contains_number, "scope" to R.string.export_chapter_index,
            "error" to R.string.error_scope_input
        )

        override fun settings() = mapOf(
            "filename" to AppConfig.episodeExportFileName.orEmpty(),
            "checkFill" to ContextCompat.getColor(requireContext(), R.color.background_menu),
            "checkBorder" to ContextCompat.getColor(requireContext(), R.color.transparent30)
        )

        override suspend fun handle(call: MethodCall): Any? {
            val activity = requireActivity() as CacheActivity
            val args = host.requireArguments()
            val url = requireNotNull(args.getString("url"))
            when (call.method) {
                "preview", "blur" -> {
                    val script = call.arguments as? String ?: return null
                    if (call.method == "blur") {
                        if (tryParesExportFileName(script) && script.isNotEmpty()) {
                            AppConfig.episodeExportFileName = script
                        }
                        return null
                    }
                    val book = activity.adapter.getItems().firstOrNull { it.bookUrl == url }
                    if (book == null) {
                        AppLog.put("未找到书籍，url is $url")
                        return "Error"
                    }
                    if (!tryParesExportFileName(script) || script.isEmpty()) return "Error"
                    return "${getString(R.string.result_analyzed)}: ${book.getExportFileName("epub", 1, script)}"
                }
                "export" -> {
                    val scope = call.argument<String>("scope")
                    if (scope != null && !verificationField(scope)) return false
                    val size = call.argument<String>("size")?.toIntOrNull() ?: 1
                    activity.startExport(requireNotNull(args.getString("path")), url, scope, size)
                }
                "cancel" -> Unit
                else -> return null
            }
            host.dismissAllowingStateLoss()
            return true
        }
    }
}
