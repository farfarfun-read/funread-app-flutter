package com.farfarfun.funread.ui.about

import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.help.update.AppUpdate
import com.farfarfun.funread.help.update.AppUpdateGitHub
import com.farfarfun.funread.model.Download
import com.farfarfun.funread.ui.widget.text.ScrollTextView
import com.farfarfun.funread.utils.openUrl
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.toastOnUi
import io.noties.markwon.Markwon
import io.noties.markwon.ext.tables.TablePlugin
import io.noties.markwon.html.HtmlPlugin
import io.noties.markwon.image.glide.GlideImagesPlugin

class UpdateDialog() : BaseDialogFragment(updateLayout) {

    constructor(updateInfo: AppUpdate.UpdateInfo) : this() {
        arguments = Bundle().apply {
            putString("newVersion", updateInfo.tagName)
            putString("updateBody", updateInfo.updateLog)
            putString("url", updateInfo.downloadUrl)
            putString("name", updateInfo.fileName)
            putString("releasePageUrl", updateInfo.releasePageUrl)
        }
    }

    override fun onStart() {
        super.onStart()
        setLayout(0.9f, ViewGroup.LayoutParams.WRAP_CONTENT)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        val updateBody = arguments?.getString("updateBody")
        if (updateBody == null) {
            toastOnUi("没有数据")
            dismiss()
            return
        }
        bindUpdateActions(view)
        val notes = view.findViewById<ScrollTextView>(R.id.text_view)
        notes.post {
            Markwon.builder(requireContext())
                .usePlugin(GlideImagesPlugin.create(requireContext()))
                .usePlugin(HtmlPlugin.create())
                .usePlugin(TablePlugin.create(requireContext()))
                .build()
                .setMarkdown(notes, updateBody)
        }
    }

    internal fun startDownload() {
        val url = arguments?.getString("url")
        val name = arguments?.getString("name")
        if (!url.isNullOrBlank() && !name.isNullOrBlank()) {
            Download.start(requireContext(), url, name)
            toastOnUi(R.string.download_start)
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
