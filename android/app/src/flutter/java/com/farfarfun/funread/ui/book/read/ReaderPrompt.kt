package com.farfarfun.funread.ui.book.read

import android.content.DialogInterface
import android.view.View
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderListDialog
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.utils.activity
import com.farfarfun.funread.utils.getCompatColor
import com.farfarfun.funread.utils.showDialogFragment
import io.flutter.plugin.common.MethodCall

internal fun View.confirmBrowser() {
    activity?.showDialogFragment<ReaderPrompt>()
}

internal fun ReadMenu.confirmChapter() {
    activity?.showDialogFragment<ReaderPrompt> { putBoolean("chapter", true) }
}

class ReaderPrompt : ReaderListDialog(height = 164) {
    private val chapter get() = requireArguments().getBoolean("chapter")
    private val menu get() = checkNotNull(requireActivity().findViewById<ReadMenu>(R.id.read_menu))
    private var answered = false

    override fun panel() = Panel()

    override fun onCancel(dialog: DialogInterface) {
        if (chapter && !answered) menu.upSeekBar()
        super.onCancel(dialog)
    }

    private fun answer(yes: Boolean) {
        if (answered || dialog?.isShowing != true) return
        answered = true
        if (chapter) {
            if (yes) menu.acceptChapter() else menu.upSeekBar()
        } else {
            AppConfig.readUrlInBrowser = yes
        }
        dismissAllowingStateLoss()
    }

    class Panel : ReaderPane("readerPrompt") {
        private val host get() = requireParentFragment() as ReaderPrompt
        override fun shouldAttachEngineToActivity() = false
        override val labels get() = mapOf(
            "title" to if (host.chapter) R.string.reader_chapter_jump else R.string.open_fun,
            "ok" to if (host.chapter) R.string.yes else android.R.string.ok,
            "cancel" to R.string.no
        )

        override fun settings() = mapOf(
            "labels" to labels.mapValues { (key, id) ->
                if (key == "title") getString(id) else getString(id).uppercase(resources.configuration.locales[0])
            },
            "message" to getString(if (host.chapter) R.string.reader_chapter_jump_message else R.string.use_browser_open),
            "background" to requireContext().getCompatColor(R.color.background_card)
        )

        override suspend fun handle(call: MethodCall) {
            when (call.method) {
                "height" -> host.resize(call.arguments as Int)
                "cancel", "ok" -> host.answer(call.method == "ok")
            }
        }
    }
}
