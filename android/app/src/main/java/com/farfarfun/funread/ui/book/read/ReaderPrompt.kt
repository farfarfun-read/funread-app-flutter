package com.farfarfun.funread.ui.book.read

import android.content.DialogInterface
import android.view.View
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ConfirmationDialog
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.utils.activity
import com.farfarfun.funread.utils.showDialogFragment

internal fun View.confirmBrowser() {
    activity?.showDialogFragment<ReaderPrompt>()
}

internal fun ReadMenu.confirmChapter(bookUrl: String, count: Int, position: Int) {
    activity?.showDialogFragment<ReaderPrompt> {
        putBoolean("chapter", true)
        putString("bookUrl", bookUrl)
        putInt("count", count)
        putInt("position", position)
    }
}

class ReaderPrompt : ConfirmationDialog() {
    private val chapter get() = requireArguments().getBoolean("chapter")
    private val menu get() = checkNotNull(requireActivity().findViewById<ReadMenu>(R.id.read_menu))
    override val title get() = if (chapter) R.string.reader_chapter_jump else R.string.open_fun
    override val positive get() = if (chapter) R.string.yes else android.R.string.ok
    override val message get() = getString(
        if (chapter) R.string.reader_chapter_jump_message else R.string.use_browser_open
    )

    override fun onCancel(dialog: DialogInterface) {
        if (chapter && !answered) menu.upSeekBar()
        super.onCancel(dialog)
    }

    override fun answer(yes: Boolean) {
        if (chapter) {
            if (yes) {
                val args = requireArguments()
                menu.acceptChapter(args.getString("bookUrl"), args.getInt("count"), args.getInt("position", -1))
            } else menu.upSeekBar()
        } else {
            AppConfig.readUrlInBrowser = yes
        }
    }
}
