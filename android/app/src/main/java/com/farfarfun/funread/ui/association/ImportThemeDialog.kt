package com.farfarfun.funread.ui.association

import com.farfarfun.funread.R
import com.farfarfun.funread.api.themeImports
import com.farfarfun.funread.help.config.ThemeConfig

class ImportThemeDialog() : ImportDialog<ThemeConfig.Config, ThemeConfig.Config>(R.string.import_theme, themeImports) {
    constructor(source: String, finishOnDismiss: Boolean = false) : this() {
        initSource(source, finishOnDismiss)
    }
}
