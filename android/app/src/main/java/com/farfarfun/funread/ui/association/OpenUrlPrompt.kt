package com.farfarfun.funread.ui.association

import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.utils.dpToPx
import io.flutter.plugin.common.MethodCall

abstract class OpenUrlPrompt : SourcePrompt(200) {
    protected abstract fun confirm()
    private lateinit var message: String

    protected fun showPrompt(message: String) {
        this.message = message
        attachPanel { Panel() }
    }

    class Panel : ReaderPane("openUrl") {
        private val host get() = requireParentFragment() as OpenUrlPrompt
        private var answered = false
        override fun shouldAttachEngineToActivity() = false
        override val labels = emptyMap<String, Int>()
        override fun settings() = mapOf("message" to host.message, "toolbar" to host.toolbar(false))

        override suspend fun handle(call: MethodCall): Any? {
            val dialog = host
            if (answered) return null
            when (call.method) {
                "menu" -> if (call.arguments == true) capturePickerBack(host.dialog) else releasePickerBack()
                "item" -> host.sourceAction(call.arguments as Int)
                "height" -> checkNotNull(dialog.requireView().findViewById<android.view.View>(R.id.dialog_flutter_content)).run {
                    val limit = (resources.configuration.screenHeightDp - 56).coerceAtLeast(152)
                    val requested = (call.arguments as Int).coerceAtMost(limit).dpToPx()
                    layoutParams = layoutParams.also { it.height = requested }
                }
                "ok", "cancel" -> {
                    if (dialog.dialog?.isShowing != true) return null
                    answered = true
                    if (call.method == "ok") dialog.confirm() else dialog.dismiss()
                }
                else -> error("Unknown link confirmation action")
            }
            return null
        }
    }
}
