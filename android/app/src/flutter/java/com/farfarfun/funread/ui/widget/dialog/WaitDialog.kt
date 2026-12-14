package com.farfarfun.funread.ui.widget.dialog

import android.content.Context
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderWindow
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.getCompatColor
import io.flutter.plugin.common.MethodCall

class WaitDialog(context: Context) : ReaderWindow(context, "wait") {
    private var message = context.getString(R.string.loading)

    init {
        setCanceledOnTouchOutside(false)
        panel.layoutParams = panel.layoutParams.apply { height = 70.dpToPx() }
    }

    fun setText(text: String): WaitDialog = apply {
        message = text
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
