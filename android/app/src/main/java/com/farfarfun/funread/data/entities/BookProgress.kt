package com.farfarfun.funread.data.entities

import com.farfarfun.funread.model.NativeCore
import java.lang.reflect.Modifier

data class BookProgress(
    val name: String,
    val author: String,
    val durChapterIndex: Int,
    val durChapterPos: Int,
    val durChapterTime: Long,
    val durChapterTitle: String?
) {

    companion object {
        // ART enumerates fields alphabetically. The host JVM uses declaration order.
        private val sortedFields by lazy {
            val fields = BookProgress::class.java.declaredFields
                .filterNot { Modifier.isStatic(it.modifiers) || it.isSynthetic }
                .map { it.name }
            fields == fields.sorted()
        }

        internal fun decode(json: String?): Result<BookProgress> = runCatching {
            requireNotNull(json?.let { NativeCore.readProgress(it.toCharArray()) }) { "阅读进度格式错误" }
        }
    }

    constructor(book: Book) : this(
        name = book.name,
        author = book.author,
        durChapterIndex = book.durChapterIndex,
        durChapterPos = book.durChapterPos,
        durChapterTime = book.durChapterTime,
        durChapterTitle = book.durChapterTitle
    )

    internal fun matches(book: Book) = NativeCore.progressMatches(name, author, book.name, book.author)

    internal fun uploadBytes(): ByteArray = checkNotNull(NativeCore.writeProgress(
        name.toCharArray(), author.toCharArray(), durChapterIndex,
        durChapterPos, durChapterTime, durChapterTitle?.toCharArray(), sortedFields
    ))
}
