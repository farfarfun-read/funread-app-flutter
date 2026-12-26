package com.farfarfun.funread.ui.widget.dialog

import android.os.Bundle
import androidx.fragment.app.FragmentActivity
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderFormDialog
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.model.analyzeRule.AnalyzeUrl
import com.farfarfun.funread.ui.widget.keyboard.KeyboardToolPop
import com.farfarfun.funread.utils.GSON
import io.flutter.plugin.common.MethodCall

internal fun <T> T.showUrlOptions() where T : FragmentActivity, T : KeyboardToolPop.CallBack {
    UrlOptionDialog().show(supportFragmentManager, "urlOption")
}

class UrlOptionDialog : ReaderFormDialog() {
    init {
        arguments = Bundle()
    }

    override fun panel() = Options()

    class Options : ReaderFormDialog.Editor("urlOption") {
        override val labels = mapOf("title" to R.string.url_option)
        override fun settings() = mapOf(
            "card" to requireContext().getColor(R.color.background_card),
            "charsets" to AppConst.charsets
        )

        override suspend fun handle(call: MethodCall) {
            val dialog = requireParentFragment() as UrlOptionDialog
            when (call.method) {
                "save" -> {
                    val options = AnalyzeUrl.UrlOption().apply {
                        useWebView(call.argument<Boolean>("webView") == true)
                        setMethod(call.argument("method"))
                        setCharset(call.argument("charset"))
                        setHeaders(call.argument("headers"))
                        setBody(call.argument("body"))
                        setRetry(call.argument("retry"))
                        setType(call.argument("type"))
                        setWebJs(call.argument("webJs"))
                        setJs(call.argument("js"))
                    }
                    (requireActivity() as KeyboardToolPop.CallBack).sendText(GSON.toJson(options))
                }
                "cancel" -> Unit
                else -> error("Unknown URL option action")
            }
            dialog.dismissAllowingStateLoss()
        }
    }
}
