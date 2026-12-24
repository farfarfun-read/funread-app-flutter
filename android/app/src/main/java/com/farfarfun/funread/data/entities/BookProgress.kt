package com.farfarfun.funread.data.entities

import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonObject

data class BookProgress(
    val name: String,
    val author: String,
    val durChapterIndex: Int,
    val durChapterPos: Int,
    val durChapterTime: Long,
    val durChapterTitle: String?
) {

    companion object {
        // Gson iterates declared fields. ART and the host JVM may enumerate them differently.
        private val sortedFields by lazy {
            val fields = BookProgress::class.java.declaredFields
                .filterNot { java.lang.reflect.Modifier.isStatic(it.modifiers) || it.isSynthetic }
                .map { it.name }
            val keys = listOf("name", "author", "durChapterIndex", "durChapterPos", "durChapterTime", "durChapterTitle")
            when (fields) {
                keys -> false
                keys.sorted() -> true
                else -> null
            }
        }

        internal fun decode(json: String?): Result<BookProgress> {
            if (json != null && NativeCore.available) {
                NativeCore.readProgress(json.toCharArray())?.let { return Result.success(it) }
            }
            // Preserve Gson's defaults and coercions for older sync files.
            return GSON.fromJsonObject<BookProgress>(json)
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

    internal fun uploadBytes(): ByteArray {
        if (NativeCore.available) {
            sortedFields?.let { sorted ->
                NativeCore.writeProgress(name.toCharArray(), author.toCharArray(), durChapterIndex,
                    durChapterPos, durChapterTime, durChapterTitle?.toCharArray(), sorted)?.let { return it }
            }
        }
        return GSON.toJson(this).toByteArray()
    }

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
