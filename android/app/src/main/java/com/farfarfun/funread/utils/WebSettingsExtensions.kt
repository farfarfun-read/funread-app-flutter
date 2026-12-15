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

internal enum class WebTarget { PAGE, IMPORT, CONFIRM }

internal enum class WebPage(private val code: Int) {
    LOGIN(0), BROWSER(1), RSS(2);

    fun target(scheme: String?): WebTarget {
        if (NativeCore.available) {
            return when (NativeCore.webTarget(scheme.orEmpty().toByteArray(), code)) {
                0 -> WebTarget.PAGE
                1 -> WebTarget.IMPORT
                else -> WebTarget.CONFIRM
            }
        }
        return when {
            scheme == "http" || scheme == "https" -> WebTarget.PAGE
            this == RSS && scheme == "jsbridge" -> WebTarget.PAGE
            this != LOGIN && scheme == "funread" -> WebTarget.IMPORT
            this == RSS && (scheme == "legado" || scheme == "yuedu") -> WebTarget.IMPORT
            else -> WebTarget.CONFIRM
        }
    }

    fun useTitle(title: String, url: String?, current: String?): Boolean {
        if (NativeCore.available) {
            return NativeCore.usePageTitle(title.toCharArray(), url.orEmpty().toCharArray(),
                current.orEmpty().toCharArray(), this == RSS)
        }
        return title != url && title != current && title.isNotBlank() &&
            (this != RSS || url != "about:blank" && !url.orEmpty().contains(title))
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
