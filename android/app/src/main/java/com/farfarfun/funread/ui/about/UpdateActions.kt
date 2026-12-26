package com.farfarfun.funread.ui.about

import android.view.View
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.utils.getCompatColor
import io.flutter.plugin.common.MethodCall

internal val updateLayout = R.layout.dialog_update_panel

internal fun UpdateDialog.bindUpdateActions(view: View) {
    if (childFragmentManager.findFragmentById(R.id.update_actions) == null) {
        childFragmentManager.beginTransaction().add(R.id.update_actions, UpdateActions()).commitNow()
    }
}

class UpdateActions : ReaderPane("update") {
    private val host get() = requireParentFragment() as UpdateDialog
    override fun shouldAttachEngineToActivity() = false
    override val labels = mapOf(
        "download" to R.string.action_download, "now" to R.string.about_download_now,
        "page" to R.string.about_open_release_page
    )

    override fun settings() = mapOf(
        "title" to host.requireArguments().getString("newVersion").orEmpty(),
        "pill" to requireContext().getCompatColor(R.color.transparent10)
    )

    override suspend fun handle(call: MethodCall) {
        when (call.method) {
            "download" -> host.startDownload()
            "page" -> host.openRelease()
            else -> error("Unknown release action")
        }
    }
}
