package com.farfarfun.funread.api

import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.NativeCore

internal fun mainPages() = checkNotNull(
    NativeCore.mainPages(AppConfig.showDiscovery, AppConfig.showRSS, AppConfig.defaultHomePage.orEmpty())
)
