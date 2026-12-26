package com.farfarfun.funread.ui.about

import com.farfarfun.funread.ui.widget.dialog.openDocumentLink
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.utils.getCompatColor
import io.flutter.plugin.common.MethodCall

class UpdateActions : ReaderPane("update") {
    private val host get() = requireParentFragment() as UpdateDialog
    override fun shouldAttachEngineToActivity() = false
    override val labels = mapOf(
        "download" to R.string.action_download, "now" to R.string.about_download_now,
        "page" to R.string.about_open_release_page
    )

    override fun settings() = mapOf(
        "title" to host.requireArguments().getString("newVersion").orEmpty(),
        "content" to host.requireArguments().getString("updateBody").orEmpty(),
        "pill" to requireContext().getCompatColor(R.color.transparent10)
    )

    override suspend fun handle(call: MethodCall) {
        when (call.method) {
            "height" -> host.resize((call.arguments as Int).coerceIn(115, 475))
            "link" -> requireContext().openDocumentLink(call.arguments as String)
            "download" -> host.startDownload()
            "page" -> host.openRelease()
            else -> error("Unknown release action")
        }
    }
}
