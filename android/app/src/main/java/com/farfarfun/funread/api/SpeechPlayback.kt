package com.farfarfun.funread.api

import com.farfarfun.funread.ui.book.read.page.entities.TextChapter

internal class SpeechPlayback(
    val content: List<String>, val entries: IntArray,
    val position: Int, val index: Int, val offset: Int
)

internal fun speechPlayback(
    chapter: TextChapter, page: Int, start: Int, split: Boolean, last: Boolean
): SpeechPlayback? {
    if (!chapter.isCompleted) return null
    val content = chapter.getNeedReadAloud(0, split, 0).speechQueue()
    val (position, index, offset) = checkNotNull(chapter.speechCursor(page, start, split, last, content.size)) {
        "无法定位朗读段落"
    }
    val fragments = if (split) chapter.getParagraphs(true) else emptyList()
    val entries = speechEntries(content) { fragments.getOrNull(it)?.isParagraphEnd == false }
    return SpeechPlayback(content, entries, position, index, offset)
}
