package com.farfarfun.funread.base

import android.content.Context
import com.farfarfun.funread.R
import com.farfarfun.funread.lib.theme.filletBackground
import io.flutter.plugin.common.MethodCall

internal fun Context.confirmationSettings(labels: Map<String, Int>, message: String) = mapOf(
    "labels" to labels.mapValues { (key, id) ->
        if (key == "title") getString(id) else getString(id).uppercase(resources.configuration.locales[0])
    },
    "message" to message
)

abstract class ConfirmationDialog : ReaderListDialog(height = 164, widthFraction = 0.95f) {
    protected abstract val title: Int
    protected abstract val message: String
    protected open val positive get() = R.string.yes
    protected abstract fun answer(yes: Boolean)
    protected var answered = false
        private set

    override fun onStart() {
        dialog?.window?.run {
            setBackgroundDrawable(context.filletBackground)
            decorView.clipToOutline = true
        }
        super.onStart()
    }

    override fun panel() = Panel()

    private fun finish(yes: Boolean) {
        if (answered || dialog?.isShowing != true) return
        answered = true
        answer(yes)
        dismissAllowingStateLoss()
    }

    class Panel : ReaderPane("readerPrompt") {
        private val host get() = requireParentFragment() as ConfirmationDialog
        override fun shouldAttachEngineToActivity() = false
        override val labels get() = mapOf(
            "title" to host.title, "ok" to host.positive, "cancel" to R.string.no
        )

        override fun settings() = requireContext().confirmationSettings(labels, host.message)

        override suspend fun handle(call: MethodCall) {
            when (call.method) {
                "height" -> host.resize(call.arguments as Int)
                "cancel", "ok" -> host.finish(call.method == "ok")
            }
        }
    }
}
