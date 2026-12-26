package com.farfarfun.funread.ui.widget.dialog

import android.content.Context
import android.net.Uri
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.utils.openUrl
import io.flutter.plugin.common.MethodCall

internal fun Context.openDocumentLink(value: String) {
    val uri = Uri.parse(value)
    when (uri.scheme?.lowercase()) {
        "https", "http" -> if (!uri.host.isNullOrBlank()) openUrl(uri)
        "mailto" -> openUrl(uri)
    }
}

class PlainTextPanel : ReaderPane("plainText") {
    private val host get() = requireParentFragment() as TextDialog
    override fun shouldAttachEngineToActivity() = false
    override val labels = mapOf("close" to R.string.close)

    override fun settings(): Map<String, Any> {
        val text = requireArguments().getString("text").orEmpty()
        val mode = host.arguments?.getString("mode") ?: TextDialog.Mode.TEXT.name
        return buildMap {
            put("title", host.arguments?.getString("title").orEmpty())
            put("seconds", host.seconds)
            if (mode == TextDialog.Mode.TEXT.name) {
                // The preview cutoff can split a surrogate pair.
                put("units", IntArray(text.length) { text[it].code })
            } else {
                put("content", text)
                put("markdown", mode == TextDialog.Mode.MD.name)
            }
        }
    }

    fun showSeconds(seconds: Int) {
        channel.invokeMethod("seconds", seconds)
    }

    override suspend fun handle(call: MethodCall) {
        when (call.method) {
            "close" -> host.dismissAllowingStateLoss()
            "link" -> requireContext().openDocumentLink(call.arguments as String)
            else -> error("无效文本操作")
        }
    }
}
