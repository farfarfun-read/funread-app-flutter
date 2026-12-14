package com.farfarfun.funread.ui.file

import com.farfarfun.funread.lib.dialogs.SelectItem
import com.farfarfun.funread.lib.dialogs.alert

internal fun HandleFileActivity.showFileActions(title: String, actions: List<SelectItem<Int>>) {
    alert(title) {
        items(actions) { _, _, index -> chooseFileAction(index) }
        onCancelled { finish() }
    }
}
