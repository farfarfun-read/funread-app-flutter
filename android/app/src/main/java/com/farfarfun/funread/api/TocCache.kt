package com.farfarfun.funread.api

import com.farfarfun.funread.utils.recoverFile
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.book.isLocalTxt
import com.farfarfun.funread.utils.MD5Utils
import java.io.File
import java.util.concurrent.Callable

// Acquire the database first. Keep the file lock through commit, including any rollback of staged moves.
internal fun <T> editTocCache(book: Book, block: (TocCache) -> T): T {
    val cache = TocCache(book)
    val lock = BookHelp.chapterLock.writeLock()
    var acquired = false
    lateinit var processor: ContentProcessor
    try {
        val result = try {
            appDb.runInTransaction(Callable {
                lock.lock()
                acquired = true
                processor = ContentProcessor.get(book)
                block(cache)
            })
        } catch (error: Throwable) {
            cache.rollback(error)
            throw error
        }
        processor.upRemoveSameTitle(cache.destination)
        return result
    } finally {
        if (acquired) lock.unlock()
    }
}

internal class TocCache(book: Book) {
    var destination = book
        private set
    private val folder = File(BookHelp.cachePath, book.getFolderName())
    private val text = book.isLocalTxt
    private val revision = book.latestChapterTime
    private val moves = mutableListOf<Pair<File, File>>()

    // A TXT chapter URL includes its old index. Preserve edits only for the exact original byte range.
    private fun key(row: BookChapter): String {
        val identity = if (text && row.start != null && row.end != null) {
            "txt:${row.start}:${row.end}"
        } else "url:${row.url}"
        return ".toc-" + MD5Utils.md5Encode(identity)
    }

    private fun move(from: File, target: File) {
        check(from.isFile && !target.exists() && from.renameTo(target)) { "无法移动章节缓存 ${from.name}" }
        moves.add(from to target)
    }

    fun relocate(updated: Book) {
        val target = File(BookHelp.cachePath, updated.getFolderName())
        if (target != folder) {
            check(!target.exists()) { "目标书籍缓存已存在" }
            if (folder.exists()) {
                check(folder.isDirectory && folder.renameTo(target)) { "无法迁移书籍缓存" }
                moves.add(folder to target)
            }
        }
        destination = updated
    }

    fun reindex(before: List<BookChapter>, after: List<BookChapter>, replacedEpub: Boolean = false) {
        if (!folder.exists()) return
        val files = checkNotNull(folder.list()) { "无法读取章节缓存" }.toHashSet()
        // Earlier Android versions keep the last complete write in a sibling backup.
        if (files.any { it.endsWith(".nb.bak") }) {
            for (row in before) {
                val name = row.getFileName()
                val backup = "$name.bak"
                if (backup !in files) continue
                check(File(folder, backup).isFile) { "无效的旧章节缓存 $backup" }
                check(File(folder, name).recoverFile()) { "无法恢复章节缓存 $name" }
                check(!File(folder, backup).exists()) { "无法恢复旧章节缓存 $name" }
                files.remove(backup)
                files.add(name)
            }
        }
        for (suffix in listOf("nb", "nr")) {
            if (files.none { it.endsWith(".$suffix") || (suffix == "nb" && it.endsWith(".nb.bak")) }) continue
            // Stage both sides of a swap before publishing either one. Unmatched TXT edits await undo.
            for (row in before) {
                val old = row.getFileName(suffix)
                if (old !in files) continue
                // EPUB stores generated text and edits in identical files. Retain the previous
                // edition separately so a matching href cannot hide updated source text.
                val edition = if (replacedEpub && suffix == "nb") "-$revision" else ""
                val parked = "${key(row)}$edition.$suffix"
                move(File(folder, old), File(folder, parked))
                files.remove(old)
                files.add(parked)
            }
            for (row in after) {
                val target = row.getFileName(suffix)
                check(target !in files && (suffix != "nb" || "$target.bak" !in files)) {
                    "章节缓存已被占用 $target"
                }
                val parked = "${key(row)}.$suffix"
                if (parked in files) {
                    move(File(folder, parked), File(folder, target))
                    files.remove(parked)
                }
            }
        }
    }

    fun rollback(error: Throwable) {
        for ((from, to) in moves.asReversed()) {
            runCatching {
                check(!from.exists() && to.renameTo(from)) { "无法恢复章节缓存 ${from.name}" }
            }.onFailure { error.addSuppressed(it) }
        }
    }
}
