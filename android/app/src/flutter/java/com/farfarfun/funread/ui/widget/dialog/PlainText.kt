package com.farfarfun.funread.ui.widget.dialog

import android.view.View
import androidx.constraintlayout.widget.ConstraintLayout
import androidx.core.view.updateLayoutParams
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.databinding.DialogTextViewBinding
import com.farfarfun.funread.utils.dpToPx
import io.flutter.plugin.common.MethodCall

internal fun TextDialog.showTextPanel(binding: DialogTextViewBinding, text: String?) {
    binding.toolBar.visibility = View.GONE
    if (text == null) {
        binding.textPanel.updateLayoutParams<ConstraintLayout.LayoutParams> {
            height = 56.dpToPx()
            bottomToBottom = ConstraintLayout.LayoutParams.UNSET
        }
        binding.textView.updateLayoutParams<ConstraintLayout.LayoutParams> {
            topToBottom = R.id.text_panel
        }
    } else {
        binding.textView.visibility = View.GONE
    }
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
        val text = requireArguments().getString("text")
        return buildMap {
            put("title", host.arguments?.getString("title").orEmpty())
            // The 32,768-unit cutoff can split a surrogate pair. Preserve the original code units.
            if (text != null) put("units", IntArray(text.length) { text[it].code })
        }
    }

    override suspend fun handle(call: MethodCall) {
        check(call.method == "close")
        host.dismissAllowingStateLoss()
    }
}
