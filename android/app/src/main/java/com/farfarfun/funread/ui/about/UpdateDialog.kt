package com.farfarfun.funread.ui.about

import android.content.res.ColorStateList
import android.graphics.Color
import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.databinding.DialogUpdateBinding
import com.farfarfun.funread.help.update.AppUpdate
import com.farfarfun.funread.help.update.AppUpdateGitHub
import com.farfarfun.funread.lib.theme.accentColor
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.model.Download
import com.farfarfun.funread.utils.ColorUtils
import com.farfarfun.funread.utils.openUrl
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.toastOnUi
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import io.noties.markwon.Markwon
import io.noties.markwon.ext.tables.TablePlugin
import io.noties.markwon.html.HtmlPlugin
import io.noties.markwon.image.glide.GlideImagesPlugin

class UpdateDialog() : BaseDialogFragment(R.layout.dialog_update) {

    constructor(updateInfo: AppUpdate.UpdateInfo) : this() {
        arguments = Bundle().apply {
            putString("newVersion", updateInfo.tagName)
            putString("updateBody", updateInfo.updateLog)
            putString("url", updateInfo.downloadUrl)
            putString("name", updateInfo.fileName)
            putString("releasePageUrl", updateInfo.releasePageUrl)
        }
    }

    val binding by viewBinding(DialogUpdateBinding::bind)

    override fun onStart() {
        super.onStart()
        setLayout(0.9f, ViewGroup.LayoutParams.WRAP_CONTENT)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        binding.toolBar.setBackgroundColor(primaryColor)
        binding.toolBar.title = arguments?.getString("newVersion")
        val updateBody = arguments?.getString("updateBody")
        if (updateBody == null) {
            toastOnUi("没有数据")
            dismiss()
            return
        }
        binding.textView.post {
            Markwon.builder(requireContext())
                .usePlugin(GlideImagesPlugin.create(requireContext()))
                .usePlugin(HtmlPlugin.create())
                .usePlugin(TablePlugin.create(requireContext()))
                .build()
                .setMarkdown(binding.textView, updateBody)
        }

        val onAccent = if (ColorUtils.isColorLight(accentColor)) Color.BLACK else Color.WHITE
        binding.btnDownload.backgroundTintList = ColorStateList.valueOf(accentColor)
        binding.btnDownload.setTextColor(onAccent)

        val startDownload = {
            val url = arguments?.getString("url")
            val name = arguments?.getString("name")
            if (!url.isNullOrBlank() && !name.isNullOrBlank()) {
                Download.start(requireContext(), url, name)
                toastOnUi(R.string.download_start)
                dismiss()
            }
        }

        binding.btnDownload.setOnClickListener { startDownload() }
        binding.btnReleasePage.setOnClickListener {
            val pageUrl = arguments?.getString("releasePageUrl")
                ?.takeIf { it.isNotBlank() }
                ?: AppUpdateGitHub.RELEASES_PAGE_URL
            requireContext().openUrl(pageUrl)
            dismiss()
        }

        binding.toolBar.inflateMenu(R.menu.app_update)
        binding.toolBar.setOnMenuItemClickListener {
            when (it.itemId) {
                R.id.menu_download -> startDownload()
            }
            return@setOnMenuItemClickListener true
        }
    }

}
