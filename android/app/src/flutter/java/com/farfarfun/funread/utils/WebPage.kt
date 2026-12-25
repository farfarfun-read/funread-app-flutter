package com.farfarfun.funread.utils

import com.farfarfun.funread.model.NativeCore

internal enum class WebPage(private val code: Int) {
    LOGIN(0), BROWSER(1), RSS(2);

    fun target(scheme: String?) = when (NativeCore.webTarget(scheme.orEmpty().toByteArray(), code)) {
        0 -> WebTarget.PAGE
        1 -> WebTarget.IMPORT
        else -> WebTarget.CONFIRM
    }

    fun useTitle(title: String, url: String?, current: String?) =
        NativeCore.usePageTitle(title.toCharArray(), url.orEmpty().toCharArray(),
            current.orEmpty().toCharArray(), this == RSS)
}

internal fun webBackAction(custom: Boolean, back: Boolean, history: Int, fullscreen: Boolean) =
    NativeCore.webBack(custom, back, history, fullscreen)
