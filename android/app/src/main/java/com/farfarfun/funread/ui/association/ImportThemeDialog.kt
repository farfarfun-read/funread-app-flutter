package com.farfarfun.funread.ui.association

import android.os.Bundle
import androidx.fragment.app.viewModels
import com.farfarfun.funread.R
import com.farfarfun.funread.help.config.ThemeConfig

class ImportThemeDialog() : ImportDialog<ThemeConfig.Config, ThemeConfig.Config>(R.string.import_theme) {

    constructor(source: String, finishOnDismiss: Boolean = false) : this() {
        arguments = Bundle().apply {
            putString("source", source)
            putBoolean("finishOnDismiss", finishOnDismiss)
        }
    }

    override val viewModel by viewModels<ImportThemeViewModel>()
    override fun name(item: ThemeConfig.Config) = item.themeName
    override fun updated(item: ThemeConfig.Config, local: ThemeConfig.Config) = item != local
}
