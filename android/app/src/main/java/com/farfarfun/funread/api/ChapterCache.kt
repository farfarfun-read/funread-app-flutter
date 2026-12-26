package com.farfarfun.funread.api

import android.util.AtomicFile
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.book.isEpub
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.book.isLocalTxt
import com.farfarfun.funread.help.book.isOnLineTxt
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.localBook.LocalBook
import com.farfarfun.funread.utils.StringUtils
import com.farfarfun.funread.utils.createFileIfNotExist
import com.farfarfun.funread.utils.postEvent
import java.io.File
import kotlin.concurrent.read
import kotlin.concurrent.write

/** Cache identity follows the stored directory. Always enter Room before taking the write lock. */
internal class ChapterCache(private val book: Book, private val chapter: BookChapter) {
    private fun file(suffix: String = "nb") = File(File(BookHelp.cachePath, book.getFolderName()), chapter.getFileName(suffix))

    private fun current(): Boolean {
        if (chapter.bookUrl != book.bookUrl) return false
        val stored = readerChapter(book.bookUrl, chapter.index)
            // Online previews may precede the first directory write. A removed local book cannot.
            ?: return (!book.isLocal || appDb.bookDao.has(book.bookUrl)) &&
                appDb.bookChapterDao.getChapterCount(book.bookUrl) == 0
        return stored.url == chapter.url && stored.title == chapter.title &&
            (!book.isLocalTxt || (stored.start == chapter.start && stored.end == chapter.end))
    }

    fun hasContent(): Boolean {
        if (book.isLocalTxt || chapter.isVolumePlaceholder()) return true
        val target = file()
        return BookHelp.chapterLock.read { target.isFile || File(target.path + ".bak").isFile } && current()
    }

    fun read(strict: Boolean): String? {
        val cached = BookHelp.readCache(file())
        if ((cached != null || book.isLocal) && !current()) return null
        if (cached != null) return cached.takeIf(String::isNotEmpty)
        if (!book.isLocal) return null
        val local = LocalBook.getContent(book, chapter, strict)
        if (local != null && book.isEpub) save(local)
        return local
    }

    fun save(content: String) {
        if (content.isEmpty()) return
        val bytes = content.toByteArray()
        appDb.runInTransaction {
            check(current()) { "目录已变化，不能覆盖其他章节" }
            BookHelp.writeCache(file(), bytes)
            if (book.isOnLineTxt && AppConfig.tocCountWords) {
                val count = StringUtils.wordCountFormat(content.length)
                chapter.wordCount = count
                appDb.bookChapterDao.upWordCount(chapter.bookUrl, chapter.url, count)
            }
        }
    }

    fun downloaded(content: String) {
        try {
            save(content)
            postEvent(EventBus.SAVE_CONTENT, book to chapter)
        } catch (error: Exception) {
            AppLog.put("保存正文失败 ${book.name} ${chapter.title}", error)
        }
    }

    fun delete() {
        appDb.runInTransaction {
            if (current()) BookHelp.chapterLock.write { AtomicFile(file()).delete() }
        }
    }

    fun removeSameTitle() = BookHelp.chapterLock.read { !file("nr").exists() }

    fun setRemoveSameTitle(remove: Boolean) {
        appDb.runInTransaction {
            check(current()) { "目录已变化，不能覆盖其他章节" }
            val markers = ContentProcessor.get(book).removeSameTitleCache
            val marker = file("nr")
            BookHelp.chapterLock.write {
                if (remove) {
                    check(!marker.exists() || marker.delete()) { "无法删除章节标记" }
                    markers.remove(marker.name)
                } else {
                    marker.createFileIfNotExist()
                    markers.add(marker.name)
                }
            }
        }
    }
}
