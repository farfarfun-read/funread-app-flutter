package com.farfarfun.funread.ui.book.read.config

import android.content.Context
import android.view.KeyEvent
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderWindow
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.utils.defaultSharedPreferences
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.getCompatColor
import com.farfarfun.funread.utils.getPrefString
import com.farfarfun.funread.utils.hideSoftInput
import com.farfarfun.funread.utils.setLayout
import io.flutter.plugin.common.MethodCall

class PageKeyDialog(context: Context) : ReaderWindow(context, "pageKeys") {
    private var editing = false
    override val labels = mapOf(
        "title" to R.string.custom_page_key, "prev" to R.string.prev_page_key,
        "next" to R.string.next_page_key, "help" to R.string.page_key_set_help,
        "reset" to R.string.reset
    )

    override fun onStart() {
        super.onStart()
        setLayout(0.9f, 320.dpToPx())
    }

    override fun settings() = mapOf(
        "button" to context.getCompatColor(R.color.btn_bg_press),
        "titleColor" to android.widget.TextView(context).currentTextColor,
        "prev" to context.getPrefString(PreferKey.prevKeys).orEmpty(),
        "next" to context.getPrefString(PreferKey.nextKeys).orEmpty()
    )

    override fun handle(call: MethodCall) {
        when (call.method) {
            "height" -> {
                val decor = requireNotNull(window).decorView
                setLayout(0.9f, (call.arguments as Int).dpToPx() + decor.paddingTop + decor.paddingBottom)
            }
            "editing" -> editing = call.arguments == true
            "save" -> {
                context.defaultSharedPreferences.edit()
                    .putString(PreferKey.prevKeys, call.argument<String>("prev")!!)
                    .putString(PreferKey.nextKeys, call.argument<String>("next")!!)
                    .apply()
                panel.post { dismiss() }
            }
            else -> error("Unknown page key action")
        }
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        if (editing && keyCode != KeyEvent.KEYCODE_BACK && keyCode != KeyEvent.KEYCODE_DEL) {
            channel.invokeMethod("key", keyCode)
            return true
        }
        return super.onKeyDown(keyCode, event)
    }

    override fun onStop() {
        panel.hideSoftInput()
        editing = false
        super.onStop()
    }
}
