package com.farfarfun.funread.ui.widget.dialog

import android.content.Context
import android.text.Layout
import android.widget.TextView
import kotlin.math.ceil
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderWindow
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.getCompatColor
import io.flutter.plugin.common.MethodCall

class WaitDialog(context: Context) : ReaderWindow(context, "wait") {
    private var message = context.getString(R.string.loading)
    private val paint = TextView(context).paint

    init {
        setCanceledOnTouchOutside(false)
        panel.layoutParams = panel.layoutParams.apply {
            width = messageWidth()
            height = 70.dpToPx()
        }
    }

    private fun messageWidth(): Int {
        val decor = requireNotNull(window).decorView
        val available = context.resources.displayMetrics.widthPixels - decor.paddingLeft - decor.paddingRight
        // Match the original wrap_content width including the spinner and both sets of padding.
        return (ceil(Layout.getDesiredWidth(message, paint)).toInt() + 82.dpToPx()).coerceAtMost(available)
    }

    fun setText(text: String): WaitDialog = apply {
        message = text
        panel.layoutParams = panel.layoutParams.apply { width = messageWidth() }
        if (isShowing) channel.invokeMethod("message", text)
    }

    fun setText(res: Int) = setText(context.getString(res))

    override fun settings() = mapOf(
        "message" to message,
        "background" to context.getCompatColor(R.color.background)
    )

    override fun handle(call: MethodCall) {
        require(call.method == "height")
        val pixels = (call.arguments as Int).dpToPx()
        panel.layoutParams = panel.layoutParams.apply { height = pixels }
    }
}
