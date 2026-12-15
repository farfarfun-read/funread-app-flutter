package com.farfarfun.funread.ui.association

import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.databinding.DialogAddToBookshelfBinding
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding

abstract class ShelfLinkPrompt : BaseDialogFragment(R.layout.dialog_add_to_bookshelf) {
    val binding by viewBinding(DialogAddToBookshelfBinding::bind)

    protected fun showPrompt() {
        binding.tvCancel.setOnClickListener { dismiss() }
    }

    protected fun updateLoading(loading: Boolean) {
        if (loading) binding.rotateLoading.visible() else binding.rotateLoading.gone()
    }
}
