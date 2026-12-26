package com.farfarfun.funread.ui.association

import com.farfarfun.funread.R
import com.farfarfun.funread.databinding.DialogOpenUrlConfirmBinding
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding

abstract class OpenUrlPrompt : SourcePrompt(R.layout.dialog_open_url_confirm) {
    val binding by viewBinding(DialogOpenUrlConfirmBinding::bind)
    protected abstract fun confirm()

    protected fun showPrompt(message: String) {
        initMenu(binding.toolBar, R.menu.open_url_confirm)
        binding.message.text = message
        binding.btnNegative.setOnClickListener { dismiss() }
        binding.btnPositive.setOnClickListener { confirm() }
    }
}
