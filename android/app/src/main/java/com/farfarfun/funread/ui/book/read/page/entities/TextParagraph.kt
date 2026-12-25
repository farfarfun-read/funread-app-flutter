package com.farfarfun.funread.ui.book.read.page.entities

data class TextParagraph(
    val chapterPosition: Int,
    val page: Int,
    private val end: Int,
    private val encodedLength: Int
) {
    val chapterIndices get() = chapterPosition..end
    val isParagraphEnd get() = encodedLength < 0
    val length get() = if (isParagraphEnd) encodedLength.inv() else encodedLength
}
