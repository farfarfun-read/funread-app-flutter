package com.farfarfun.funread.ui.book.read

import android.view.View
import com.farfarfun.funread.R
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.dialogs.alert

internal fun View.confirmBrowser() {
    context.alert(R.string.open_fun, R.string.use_browser_open) {
        okButton { AppConfig.readUrlInBrowser = true }
        noButton { AppConfig.readUrlInBrowser = false }
    }
}

internal fun ReadMenu.confirmChapter() {
    context.alert(R.string.reader_chapter_jump, R.string.reader_chapter_jump_message) {
        yesButton { acceptChapter() }
        noButton { upSeekBar() }
        onCancelled { upSeekBar() }
    }
}
