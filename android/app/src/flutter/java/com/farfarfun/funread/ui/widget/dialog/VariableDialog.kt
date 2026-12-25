package com.farfarfun.funread.ui.widget.dialog

import androidx.core.os.bundleOf
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderFormDialog
import com.farfarfun.funread.base.drawableBytes
import io.flutter.plugin.common.MethodCall

class VariableDialog() : ReaderFormDialog() {
    constructor(title: String, key: String, variable: String?, comment: String) : this() {
        arguments = bundleOf("title" to title, "key" to key, "variable" to variable, "comment" to comment)
    }

    override fun panel() = VariableEditor()

    class VariableEditor : ReaderFormDialog.Editor("variableEditor") {
        private val host get() = requireParentFragment() as VariableDialog
        override val labels = mapOf("save" to R.string.action_save, "comment" to R.string.variable_comment)

        override fun settings() = host.requireArguments().let {
            mapOf(
                "title" to it.getString("title").orEmpty(),
                "variable" to it.getString("variable").orEmpty(),
                "comment" to it.getString("comment").orEmpty(),
                "card" to requireContext().getColor(R.color.background_card),
                "save" to requireContext().drawableBytes(R.drawable.ic_save)
            )
        }

        override suspend fun handle(call: MethodCall) {
            val dialog = host
            when (call.method) {
                "save" -> {
                    val callback = (dialog.parentFragment as? Callback) ?: (dialog.activity as? Callback)
                    checkNotNull(callback).setVariable(dialog.requireArguments().getString("key").orEmpty(), call.arguments as String)
                }
                "cancel" -> Unit
                else -> error("Unknown variable action")
            }
            dialog.dismissAllowingStateLoss()
        }
    }

    interface Callback {
        fun setVariable(key: String, variable: String?)
    }
}
