package com.farfarfun.funread.ui.widget.dialog

import android.view.View
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.databinding.DialogTextViewBinding
import io.flutter.plugin.common.MethodCall

internal fun TextDialog.showPlainText(binding: DialogTextViewBinding, text: String) {
    binding.toolBar.visibility = View.GONE
    binding.textView.visibility = View.GONE
    binding.textPanel.visibility = View.VISIBLE
    if (childFragmentManager.findFragmentById(R.id.text_panel) == null) {
        val panel = PlainTextPanel().apply {
            requireArguments().putString("text", text)
        }
        childFragmentManager.beginTransaction().add(R.id.text_panel, panel).commitNow()
    }
}

class PlainTextPanel : ReaderPane("plainText") {
    private val host get() = requireParentFragment() as TextDialog
    override fun shouldAttachEngineToActivity() = false
    override val labels = mapOf("close" to R.string.close)

    override fun settings(): Map<String, Any> {
        val text = requireArguments().getString("text").orEmpty()
        return mapOf(
            "title" to host.requireArguments().getString("title").orEmpty(),
            // The 32,768-unit cutoff can split a surrogate pair. Preserve the original code units.
            "units" to IntArray(text.length) { text[it].code }
        )
    }

    override suspend fun handle(call: MethodCall) {
        check(call.method == "close")
        host.dismissAllowingStateLoss()
    }
}
