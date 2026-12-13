package com.farfarfun.funread.data.entities

import com.farfarfun.funread.model.NativeCore

data class BookProgress(
    val name: String,
    val author: String,
    val durChapterIndex: Int,
    val durChapterPos: Int,
    val durChapterTime: Long,
    val durChapterTitle: String?
) {

    constructor(book: Book) : this(
        name = book.name,
        author = book.author,
        durChapterIndex = book.durChapterIndex,
        durChapterPos = book.durChapterPos,
        durChapterTime = book.durChapterTime,
        durChapterTitle = book.durChapterTitle
    )

    internal fun comparePosition(book: Book): Int {
        if (NativeCore.available) {
            return NativeCore.progressOrder(
                durChapterIndex, durChapterPos, book.durChapterIndex, book.durChapterPos
            )
        }
        return if (durChapterIndex == book.durChapterIndex) {
            durChapterPos.compareTo(book.durChapterPos)
        } else {
            durChapterIndex.compareTo(book.durChapterIndex)
        }
    }
}