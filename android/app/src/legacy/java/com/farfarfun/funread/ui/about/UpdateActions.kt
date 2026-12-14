package com.farfarfun.funread.ui.about

import android.content.res.ColorStateList
import android.graphics.Color
import android.view.View
import com.farfarfun.funread.R
import com.farfarfun.funread.databinding.DialogUpdateBinding
import com.farfarfun.funread.lib.theme.accentColor
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.utils.ColorUtils

internal val updateLayout = R.layout.dialog_update

internal fun UpdateDialog.bindUpdateActions(view: View) {
    val binding = DialogUpdateBinding.bind(view)
    binding.toolBar.setBackgroundColor(primaryColor)
    binding.toolBar.title = arguments?.getString("newVersion")
    val onAccent = if (ColorUtils.isColorLight(accentColor)) Color.BLACK else Color.WHITE
    binding.btnDownload.backgroundTintList = ColorStateList.valueOf(accentColor)
    binding.btnDownload.setTextColor(onAccent)
    binding.btnDownload.setOnClickListener { startDownload() }
    binding.btnReleasePage.setOnClickListener { openRelease() }
    binding.toolBar.inflateMenu(R.menu.app_update)
    binding.toolBar.setOnMenuItemClickListener {
        if (it.itemId == R.id.menu_download) startDownload()
        true
    }
}
