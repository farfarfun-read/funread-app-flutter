package com.farfarfun.funread.ui.book.changesource

import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.data.entities.BookChapter
import io.flutter.plugin.common.MethodCall

class ChangeChapterTocAdapter(private val host: ChangeChapterSourceDialog) {
    private var items = emptyList<BookChapter>()
    private var current = 0
    private var generation = 0

    fun show(chapters: List<BookChapter>?, current: Int) {
        items = chapters.orEmpty()
        this.current = current
        generation++
        val manager = host.childFragmentManager
        val list = manager.findFragmentById(R.id.change_source_toc) as? Chapters
        if (list == null) manager.beginTransaction().add(R.id.change_source_toc, Chapters()).commitNow()
        else list.refresh()
    }

    private fun header() = mapOf(
        "generation" to generation, "current" to current, "start" to (current - 5).coerceAtLeast(0),
        "label" to "", "words" to false,
        "meta" to ByteArray(items.size) { i ->
            if (!items[i].isVolume && !items[i].tag.isNullOrEmpty()) 1 else 0
        }
    )

    class Chapters : ReaderPane("chapters") {
        private val dialog get() = requireParentFragment() as ChangeChapterSourceDialog
        private val adapter get() = dialog.tocAdapter
        private var ready = false
        override val labels = mapOf("success" to R.string.success)
        override fun settings() = mapOf(
            "picker" to true, "volume" to requireContext().getColor(R.color.btn_bg_press)
        )

        fun refresh() {
            if (ready) channel.invokeMethod("list", adapter.header())
        }

        override suspend fun handle(call: MethodCall): Any? {
            if (call.method == "ready") {
                ready = true
                return adapter.header()
            }
            if (call.argument<Int>("generation") != adapter.generation) return null
            val index = call.argument<Int>("position") ?: return null
            val items = adapter.items
            val chapter = items.getOrNull(index) ?: return null
            when (call.method) {
                "page" -> return items.subList(index, minOf(index + 48, items.size)).map {
                    listOf(it.index, it.title, it.tag, null, it.isVolume, false, true)
                }
                "open" -> dialog.clickChapter(chapter, items.getOrNull(index + 1)?.url)
                else -> error("Unknown source chapter action")
            }
            return null
        }
    }
}
