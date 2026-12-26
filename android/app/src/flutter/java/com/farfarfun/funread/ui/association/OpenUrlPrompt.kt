package com.farfarfun.funread.ui.association

import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.databinding.FlutterOpenUrlBinding
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import io.flutter.plugin.common.MethodCall

abstract class OpenUrlPrompt : SourcePrompt(R.layout.flutter_open_url) {
    val binding by viewBinding(FlutterOpenUrlBinding::bind)
    protected abstract fun confirm()
    private lateinit var message: String

    protected fun showPrompt(message: String) {
        this.message = message
        if (childFragmentManager.findFragmentById(R.id.prompt) == null) {
            childFragmentManager.beginTransaction().add(R.id.prompt, Panel()).commitNow()
        }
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
                "height" -> dialog.binding.prompt.run {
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
