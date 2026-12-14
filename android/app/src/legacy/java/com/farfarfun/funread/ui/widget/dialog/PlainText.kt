package com.farfarfun.funread.ui.widget.dialog

import com.farfarfun.funread.R
import com.farfarfun.funread.databinding.DialogTextViewBinding
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.utils.applyTint

internal fun TextDialog.showTextPanel(binding: DialogTextViewBinding, text: String?) {
    binding.toolBar.setBackgroundColor(primaryColor)
    binding.toolBar.inflateMenu(R.menu.dialog_text)
    binding.toolBar.menu.applyTint(requireContext())
    binding.toolBar.setOnMenuItemClickListener {
        if (it.itemId == R.id.menu_close) dismissAllowingStateLoss()
        true
    }
    binding.toolBar.title = arguments?.getString("title")
    if (text != null) binding.textView.text = text
}
