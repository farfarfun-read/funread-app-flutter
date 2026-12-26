package com.farfarfun.funread.ui.widget.dialog

import android.os.Bundle
import androidx.fragment.app.FragmentActivity
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderFormDialog
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.ui.widget.keyboard.KeyboardToolPop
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
                "save" -> (requireActivity() as KeyboardToolPop.CallBack).sendText(call.arguments as String)
                "cancel" -> Unit
                else -> error("Unknown URL option action")
            }
            dialog.dismissAllowingStateLoss()
        }
    }
}
