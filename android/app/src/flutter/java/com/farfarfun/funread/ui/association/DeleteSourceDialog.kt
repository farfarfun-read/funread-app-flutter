package com.farfarfun.funread.ui.association

import com.farfarfun.funread.R
import com.farfarfun.funread.base.ConfirmationDialog
import com.farfarfun.funread.utils.showDialogFragment

internal fun SourcePrompt.confirmDeleteSource() = showDialogFragment<DeleteSourceDialog>()

class DeleteSourceDialog : ConfirmationDialog() {
    private val prompt get() = requireParentFragment() as SourcePrompt
    override val title = R.string.draw
    override val message get() = prompt.deleteMessage

    override fun answer(yes: Boolean) {
        if (yes) prompt.deleteSource()
    }
}
