package com.farfarfun.funread.ui.book.read

import android.view.View
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.base.ReaderChoiceDialog
import kotlinx.coroutines.launch
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import io.flutter.plugin.common.MethodCall

class ChapterEditor : ReaderPane("chapterEditor") {
    companion object {
        fun attach(dialog: ContentEditDialog): ChapterEditor {
            dialog.binding.contentView.visibility = View.GONE
            dialog.binding.chapterEditor.visibility = View.VISIBLE
            val manager = dialog.childFragmentManager
            return manager.findFragmentById(R.id.chapter_editor) as? ChapterEditor ?: ChapterEditor().also {
                manager.beginTransaction().add(R.id.chapter_editor, it).commitNow()
            }
        }
    }

    override fun shouldAttachEngineToActivity() = false
    override val labels = emptyMap<String, Int>()
    private var ready = false
    private var revision = 0
    private var offset = 0
    var text: String? = null
        private set

    private fun snapshot() = mapOf("text" to text, "offset" to offset, "revision" to revision)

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
            "edit" -> if (call.argument<Int>("revision") == revision) {
                text = requireNotNull(call.argument<String>("text"))
            }
        }
        return null
    }
}
