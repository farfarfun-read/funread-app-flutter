package com.farfarfun.funread.ui.book.read

import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.base.ReaderChoiceDialog
import kotlinx.coroutines.launch
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import io.flutter.plugin.common.MethodCall

class ChapterEditor : ReaderPane("chapterEditor") {
    companion object {
        fun attach(dialog: ContentEditDialog): ChapterEditor {
            val manager = dialog.childFragmentManager
            return manager.findFragmentById(R.id.chapter_editor) as? ChapterEditor ?: ChapterEditor().also {
                manager.beginTransaction().add(R.id.chapter_editor, it).commitNow()
            }
        }
    }

    override fun shouldAttachEngineToActivity() = false
    private val host get() = requireParentFragment() as ContentEditDialog
    override val labels = mapOf(
        "save" to R.string.action_save, "more" to R.string.more_menu,
        "reset" to R.string.reset, "copy" to R.string.copy_all
    )

    override fun settings() = mapOf(
        "chapterTitle" to host.chapterTitle,
        "saveIcon" to requireContext().drawableBytes(R.drawable.ic_save)
    )

    fun updateTitle(value: String) {
        if (ready) channel.invokeMethod("title", value)
    }

    private var loading = false

    fun loading(dialog: ContentEditDialog, value: Boolean) {
        loading = value
        if (ready) channel.invokeMethod("loading", value)
    }

    private var ready = false
    private var revision = 0
    private var offset = 0
    var text: String? = null
        private set

    private fun snapshot() = mapOf("loading" to loading, "text" to text, "offset" to offset, "revision" to revision)

    fun editTitle(dialog: ContentEditDialog, title: String, save: (String) -> Unit) {
        dialog.viewLifecycleOwner.lifecycleScope.launch {
            ReaderChoiceDialog.edit(
                dialog.childFragmentManager, getString(R.string.edit), title, cancel = false
            )?.let(save)
        }
    }

    fun display(value: String, position: Int) {
        text = value
        offset = position.coerceIn(0, value.length)
        revision++
        if (ready) channel.invokeMethod("content", snapshot())
    }

    override suspend fun handle(call: MethodCall): Any? {
        when (call.method) {
            "ready" -> {
                ready = true
                return snapshot()
            }
            "title" -> host.requestTitleEdit()
            "save" -> host.action(R.id.menu_save)
            "reset" -> host.action(R.id.menu_reset)
            "copy" -> host.action(R.id.menu_copy_all)
            "openMenu" -> capturePickerBack(host.dialog)
            "closeMenu" -> releasePickerBack()
            "edit" -> if (!loading && call.argument<Int>("revision") == revision) {
                text = requireNotNull(call.argument<String>("text"))
                host.viewModel.content = text
            }
        }
        return null
    }
}
