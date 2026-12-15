package com.farfarfun.funread.ui.association

import com.farfarfun.funread.R
import com.farfarfun.funread.lib.dialogs.alert

internal fun SourcePrompt.confirmDeleteSource() {
    alert(R.string.draw) {
        setMessage(deleteMessage)
        noButton()
        yesButton { deleteSource() }
    }
}
