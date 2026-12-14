package com.farfarfun.funread.ui.widget.dialog

import com.farfarfun.funread.databinding.DialogTextViewBinding

internal fun TextDialog.showPlainText(binding: DialogTextViewBinding, text: String) {
    binding.textView.text = text
}
