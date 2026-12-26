package com.farfarfun.funread.ui.about

import android.os.Bundle
import android.view.View
import com.farfarfun.funread.base.ReaderListDialog
import com.farfarfun.funread.help.update.AppUpdate
import com.farfarfun.funread.help.update.AppUpdateGitHub
import com.farfarfun.funread.model.Download
import com.farfarfun.funread.utils.openUrl
import com.farfarfun.funread.utils.toastOnUi

class UpdateDialog() : ReaderListDialog(height = 235) {

    constructor(updateInfo: AppUpdate.UpdateInfo) : this() {
        arguments = Bundle().apply {
            putString("newVersion", updateInfo.tagName)
            putString("updateBody", updateInfo.updateLog)
            putString("url", updateInfo.downloadUrl)
            putString("name", updateInfo.fileName)
            putString("releasePageUrl", updateInfo.releasePageUrl)
        }
    }

    override fun panel() = UpdateActions()

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (arguments?.getString("updateBody") == null) {
            toastOnUi("没有数据")
            dismiss()
            return
        }
        super.onFragmentCreated(view, savedInstanceState)
    }

    internal fun startDownload() {
        val url = arguments?.getString("url")
        val name = arguments?.getString("name")
        if (Download.start(requireContext(), url, name)) {
            dismiss()
        }
    }

    internal fun openRelease() {
        val pageUrl = arguments?.getString("releasePageUrl")
            ?.takeIf { it.isNotBlank() }
            ?: AppUpdateGitHub.RELEASES_PAGE_URL
        requireContext().openUrl(pageUrl)
        dismiss()
    }
}
