package com.farfarfun.funread.ui.widget.dialog

import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import androidx.core.os.bundleOf
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.base.sourceSyntax
import com.farfarfun.funread.help.IntentData
import com.farfarfun.funread.utils.setLayout
import io.flutter.plugin.common.MethodCall

class CodeDialog() : BaseDialogFragment(R.layout.dialog_flutter_content) {
    constructor(code: String, disableEdit: Boolean = true, requestId: String? = null) : this() {
        arguments = bundleOf("code" to IntentData.put(code), "disableEdit" to disableEdit, "requestId" to requestId)
    }

    private val code by lazy { IntentData.get<String>(arguments?.getString("code")) }
    private val readOnly get() = arguments?.getBoolean("disableEdit") == true

    override fun onStart() {
        super.onStart()
        setLayout(1f, ViewGroup.LayoutParams.MATCH_PARENT)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (code == null) {
            dismissAllowingStateLoss()
        } else if (childFragmentManager.findFragmentById(R.id.dialog_flutter_content) == null) {
            childFragmentManager.beginTransaction().add(R.id.dialog_flutter_content, Editor()).commitNow()
        }
    }

    class Editor : ReaderPane("codeEditor") {
        private val host get() = requireParentFragment() as CodeDialog
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf("save" to R.string.action_save)

        override fun settings() = buildMap<String, Any> {
            put("code", requireNotNull(host.code))
            put("syntax", requireContext().sourceSyntax())
            if (!host.readOnly) put("save", requireContext().drawableBytes(R.drawable.ic_save))
        }

        override suspend fun handle(call: MethodCall) {
            val dialog = host
            check(call.method == "save" && !dialog.readOnly)
            val callback = (dialog.parentFragment as? Callback) ?: (dialog.activity as? Callback)
            callback?.onCodeSave(call.arguments as String, dialog.arguments?.getString("requestId"))
            dialog.dismissAllowingStateLoss()
        }
    }

    interface Callback {
        fun onCodeSave(code: String, requestId: String?)
    }
}
