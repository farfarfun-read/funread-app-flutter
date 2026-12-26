package com.farfarfun.funread.base

import android.net.http.SslError
import android.webkit.SslErrorHandler
import android.webkit.WebView
import androidx.fragment.app.FragmentActivity
import com.farfarfun.funread.R

internal fun FragmentActivity.webImageActions(save: () -> Unit, chooseFolder: () -> Unit) {
    chooseOption(R.string.save_image, listOf(getString(R.string.action_save), getString(R.string.select_folder))) {
        when (it) {
            0 -> save()
            1 -> chooseFolder()
        }
    }
}

internal fun FragmentActivity?.confirmCertificate(
    view: WebView?, handler: SslErrorHandler?, error: SslError?, login: Boolean = false
) {
    if (handler == null) return
    if (this == null || isFinishing || isDestroyed || view == null || error == null) {
        handler.cancel()
        return
    }
    val question = if (login) "继续访问可能导致登录信息泄露，是否仍要继续？" else "是否仍要继续访问？"
    var handled = false
    val prompt = readerConfirmation(R.string.web_certificate_warning, "网站 SSL 证书验证失败（${error.url}），$question",
        negative = android.R.string.cancel) { proceed ->
        if (!handled) {
            handled = true
            if (proceed == true && !isFinishing && !isDestroyed && view.isAttachedToWindow) handler.proceed()
            else handler.cancel()
        }
    }
    prompt.setOnDismissListener {
        if (!handled) {
            handled = true
            handler.cancel()
        }
    }
}
