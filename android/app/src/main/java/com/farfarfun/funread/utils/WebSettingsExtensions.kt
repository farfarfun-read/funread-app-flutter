package com.farfarfun.funread.utils

import android.annotation.SuppressLint
import android.os.Build
import android.webkit.WebChromeClient
import android.webkit.WebSettings
import android.webkit.WebView
import androidx.webkit.WebSettingsCompat
import androidx.webkit.WebViewFeature
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.NativeCore

/**
 * 设置是否夜间模式
 */
@SuppressLint("RequiresFeature")
fun WebSettings.setDarkeningAllowed(allow: Boolean) {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
        kotlin.runCatching {
            WebSettingsCompat.setAlgorithmicDarkeningAllowed(this, allow)
            return
        }.onFailure {
            it.printOnDebug()
        }
    }
    if (AppConfig.isNightTheme) {
        if (WebViewFeature.isFeatureSupported(WebViewFeature.FORCE_DARK_STRATEGY)) {
            @Suppress("DEPRECATION")
            WebSettingsCompat.setForceDarkStrategy(
                this,
                WebSettingsCompat.DARK_STRATEGY_PREFER_WEB_THEME_OVER_USER_AGENT_DARKENING
            )
        }
        if (WebViewFeature.isFeatureSupported(WebViewFeature.FORCE_DARK)) {
            @Suppress("DEPRECATION")
            WebSettingsCompat.setForceDark(
                this,
                WebSettingsCompat.FORCE_DARK_ON
            )
        }
    }
}
internal fun WebView.handleWebBack(
    custom: Boolean,
    callback: WebChromeClient.CustomViewCallback?,
    exitFullscreen: (() -> Unit)? = null
): Boolean {
    val back = !custom && canGoBack()
    val history = if (back) copyBackForwardList().size else 0
    val action = if (NativeCore.available) {
        NativeCore.webBack(custom, back, history, exitFullscreen != null)
    } else when {
        custom -> 1
        back && history > 1 -> 2
        exitFullscreen != null -> 3
        else -> 0
    }
    when (action) {
        1 -> callback?.onCustomViewHidden()
        2 -> goBack()
        3 -> exitFullscreen?.invoke()
        else -> return false
    }
    return true
}
