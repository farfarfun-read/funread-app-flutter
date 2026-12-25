package com.farfarfun.funread.base

import android.content.Context
import android.os.Bundle
import android.view.View
import androidx.fragment.app.FragmentManager
import com.farfarfun.funread.R
import io.flutter.plugin.common.MethodCall

internal fun showTextPrompt(context: Context, manager: FragmentManager, prompt: TextPrompt) {
    if (manager.isDestroyed || manager.isStateSaved) return prompt.onDismiss()
    TextPromptDialog().apply {
        request = prompt
        arguments = Bundle()
        setOnDismissListener { prompt.onDismiss() }
    }.show(manager, "textPrompt")
}

class TextPromptDialog : ReaderFormDialog() {
    // Keep callbacks, history and the input draft out of the saved instance state.
    internal var request: TextPrompt? = null

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (request == null) dismissAllowingStateLoss() else super.onFragmentCreated(view, savedInstanceState)
    }

    override fun panel() = Panel()

    class Panel : ReaderFormDialog.Editor("textPrompt") {
        private val host get() = requireParentFragment() as TextPromptDialog
        private var closed = false
        override val labels: Map<String, Int> get() = buildMap {
            val prompt = host.request ?: return@buildMap
            put("title", prompt.title)
            put("ok", android.R.string.ok)
            put("delete", R.string.delete)
            put("add", R.string.add_group)
            put("summary", R.string.custom_group_summary)
            prompt.cancel?.let { put("cancel", it) }
            prompt.extra?.let { put("extra", it.first) }
        }

        override fun settings(): Map<String, Any> {
            val prompt = host.request ?: return emptyMap()
            return mapOf(
                "hint" to prompt.hint, "initial" to prompt.initial, "message" to prompt.message.orEmpty(),
                "options" to prompt.options, "deletable" to (prompt.delete != null),
                "customGroup" to prompt.customGroup, "cancel" to (prompt.cancel != null),
                "password" to (prompt.title == R.string.set_local_password),
                "card" to requireContext().getColor(R.color.background_card)
            )
        }

        override suspend fun handle(call: MethodCall) {
            if (closed || host.dialog?.isShowing != true) return
            val input = host.request ?: return
            when (call.method) {
                "delete" -> {
                    val value = call.arguments as? String ?: return
                    if (value in input.options) input.delete?.invoke(value)
                    return
                }
                "extra" -> {
                    val (label, action) = input.extra ?: return
                    if (label != R.string.select_file) return action()
                    action()
                }
                "save" -> input.submit(
                    requireNotNull(call.argument<String>("value")),
                    input.customGroup && call.argument<Boolean>("append") == true
                )
                "cancel" -> input.onCancel()
                "dismiss" -> Unit
                else -> error("Unknown input action")
            }
            closed = true
            host.dismissAllowingStateLoss()
        }
    }
}
