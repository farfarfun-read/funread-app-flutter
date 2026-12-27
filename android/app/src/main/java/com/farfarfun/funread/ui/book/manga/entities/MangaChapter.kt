package com.farfarfun.funread.ui.book.manga.entities

import com.farfarfun.funread.api.mangaRows
import com.farfarfun.funread.data.entities.BookChapter
import java.util.concurrent.atomic.AtomicInteger

private val nextId = AtomicInteger(1)

class MangaChapter(
    val chapter: BookChapter,
    val total: Int,
    private val sources: List<String>,
    hidden: Boolean
) {
    private val rows = mangaRows(sources, chapter.isVolume, hidden)
    val imageCount get() = rows.size - 1
    val kind = rows[0]
    val size = imageCount + when (kind) { 0 -> 0; 1 -> 2; else -> 1 }
    // A chapter keeps its IDs when it moves between the previous, current and next slots.
    val first = nextId.getAndAdd(size)
    val images = if (kind == 0) first else first + 1

    operator fun contains(id: Int) = id - first in 0 until size

    fun image(id: Int): String? {
        val index = id - images
        return if (index in 0 until imageCount) sources[rows[index + 1]] else null
    }
}
