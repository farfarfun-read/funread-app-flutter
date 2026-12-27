package com.farfarfun.funread.model.localBook

import android.graphics.Bitmap
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.model.NativeCore
import org.json.JSONObject
import com.farfarfun.funread.utils.GSON
import java.io.Closeable
import java.io.File
import java.io.FilterInputStream
import java.io.InputStream
import java.io.OutputStream

abstract class ParsedDocument(var book: Book) : Closeable {
    abstract fun upBookInfo()
    abstract fun getChapterList(): ArrayList<BookChapter>
    abstract fun getContent(chapter: BookChapter): String?
    open fun getImage(href: String): InputStream? = null
    override fun close() = Unit

    // Parsed metadata must never turn a user-supplied path or a web URL into a writable file.
    protected fun writeCover(write: (OutputStream) -> Unit) {
        val target = File(LocalBook.getCoverPath(book))
        if (!book.coverUrl.isNullOrBlank() && book.coverUrl != target.path) return
        try {
            val dir = checkNotNull(target.parentFile)
            check(dir.isDirectory || dir.mkdirs() || dir.isDirectory)
            val temp = File.createTempFile(".parsed-", ".tmp", dir)
            try {
                temp.outputStream().use(write)
                if (temp.length() == 0L) return
                check(temp.renameTo(target)) { "封面保存失败" }
                book.coverUrl = target.path
            } finally {
                temp.delete()
            }
        } catch (error: Exception) {
            AppLog.put("加载书籍封面失败\n${error.localizedMessage}", error)
        }
    }

    protected fun writeJpeg(bitmap: () -> Bitmap?) = writeCover { output ->
        val image = bitmap() ?: return@writeCover
        try {
            check(image.compress(Bitmap.CompressFormat.JPEG, 90, output))
        } finally {
            image.recycle()
        }
    }
}

abstract class NativeDocument(book: Book, format: String) : ParsedDocument(book) {
    protected val id = LocalBook.getBookDescriptor(book).use { descriptor ->
        NativeCore.openDocument(descriptor.fd, format, com.farfarfun.funread.constant.AppPattern.unicodeSpaces).also {
            check(it != 0L) { "无法读取 $format 书籍" }
        }
    }

    protected fun resource(name: String) = NativeCore.documentBytes(id, name)
    protected val info by lazy { JSONObject(checkNotNull(resource("")).decodeToString()) }
    override fun close() {
        NativeCore.closeDocument(id, null)
    }
}

internal fun linkDocument(rows: ArrayList<BookChapter>, mobi: Boolean): ArrayList<BookChapter> {
    val hrefs = mutableMapOf<String, Int>()
    val ids = IntArray(rows.size) { index ->
        val chapter = rows[index]
        val href = if (mobi) chapter.url.substringAfter(':') else chapter.url
        val id = hrefs.getOrPut(href) { hrefs.size + 1 }
        if (chapter.isVolume) -id else id
    }
    val links = documentLinks(ids, mobi)
    rows.forEachIndexed { index, chapter ->
        chapter.index = index
        rows.getOrNull(links[index * 2])?.let { next ->
            chapter.variableMap["nextUrl"] = next.url
            chapter.variable = GSON.toJson(chapter.variableMap)
            if (!mobi) chapter.endFragmentId = next.startFragmentId
        }
        if (links[index * 2 + 1] != 0) chapter.url = "skip:" + chapter.url
    }
    return rows
}

abstract class BaseLocalBookParse(private val create: (Book) -> ParsedDocument) {
    private var active: ParsedDocument? = null
    private var revision = 0L
    private val readers = mutableMapOf<ParsedDocument, Int>()

    // A tentative parse must not evict the current reader until its directory has been committed.
    fun upBookInfo(book: Book) = create(book).use { it.upBookInfo() }
    fun getChapterList(book: Book) = create(book).use { it.getChapterList() }

    private fun parser(book: Book): ParsedDocument {
        val previous = active
        if (previous != null && previous.book.bookUrl == book.bookUrl && revision == book.latestChapterTime) {
            previous.book = book
            return previous
        }
        val next = create(book)
        clear()
        revision = book.latestChapterTime
        active = next
        return next
    }

    @Synchronized
    fun getContent(book: Book, chapter: BookChapter) = parser(book).getContent(chapter)

    // A provider may still be serving the image after leaving this method.
    @Synchronized
    fun getImage(book: Book, href: String): InputStream? {
        val document = parser(book)
        val stream = document.getImage(href) ?: return null
        readers[document] = (readers[document] ?: 0) + 1
        return object : FilterInputStream(stream) {
            private var closed = false

            @Synchronized
            override fun close() {
                if (closed) return
                closed = true
                try {
                    super.close()
                } finally {
                    release(document)
                }
            }
        }
    }

    @Synchronized
    private fun release(document: ParsedDocument) {
        val count = readers.getValue(document)
        if (count > 1) readers[document] = count - 1
        else {
            readers.remove(document)
            if (document !== active) document.close()
        }
    }

    @Synchronized
    fun clear() {
        val previous = active ?: return
        active = null
        if (previous !in readers) previous.close()
    }
}
