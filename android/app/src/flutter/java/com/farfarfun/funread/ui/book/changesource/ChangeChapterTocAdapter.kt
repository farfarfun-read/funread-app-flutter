package com.farfarfun.funread.ui.book.changesource

import com.farfarfun.funread.data.entities.BookChapter
import io.flutter.plugin.common.MethodCall

class ChangeChapterTocAdapter(private val host: ChangeChapterSourceDialog) {
    private var items = emptyList<BookChapter>()
    private var current = 0
    private var generation = 0

    private var busy = false
    private var visible = false

    fun attach() {
        visible = false
        items = emptyList()
    }

    fun state() = mapOf("visible" to visible, "busy" to busy, "generation" to generation)

    fun show(chapters: List<BookChapter>?, current: Int) {
        items = chapters.orEmpty()
        this.current = current
        generation++
        visible = true
        busy = chapters == null
        host.results.updatePanel()
    }

    fun loading() {
        busy = true
        host.results.updatePanel()
    }

    fun hide() {
        visible = false
        items = emptyList()
        generation++
        host.results.updatePanel()
    }

    private fun header() = mapOf(
        "generation" to generation, "current" to current, "start" to (current - 5).coerceAtLeast(0),
        "label" to "", "words" to false,
        "meta" to ByteArray(items.size) { i ->
            if (!items[i].isVolume && !items[i].tag.isNullOrEmpty()) 1 else 0
        }
    )

    fun handle(call: MethodCall): Any? {
        if (!visible) return null
        if (call.method == "ready") return header()
        if (call.argument<Int>("generation") != generation) return null
        val index = call.argument<Int>("position") ?: return null
        val chapter = items.getOrNull(index) ?: return null
        when (call.method) {
            "page" -> return items.subList(index, minOf(index + 48, items.size)).map {
                listOf(it.index, it.title, it.tag, null, it.isVolume, false, true)
            }
            "open" -> if (!busy) host.clickChapter(chapter, items.getOrNull(index + 1)?.url)
            else -> error("Unknown source chapter action")
        }
        return null
    }
}
