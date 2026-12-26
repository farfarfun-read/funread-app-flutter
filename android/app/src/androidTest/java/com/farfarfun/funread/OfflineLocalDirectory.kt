package com.farfarfun.funread

import android.graphics.pdf.PdfDocument
import android.net.Uri
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.api.reloadLocalDirectory
import com.farfarfun.funread.api.refreshLocalDetails
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.model.localBook.LocalBook
import kotlinx.coroutines.runBlocking
import me.ag2s.umdlib.domain.UmdBook
import org.junit.Assert.assertEquals
import java.io.File

internal fun checkLocalDirectories() = runBlocking {
    val root = InstrumentationRegistry.getInstrumentation().targetContext.cacheDir
    val source = File.createTempFile("local-toc", ".txt", root)
    val folder = File(root, source.name + "-new")
    check(folder.mkdir())
    val target = File(folder, source.name)
    source.writeText("Part 1\nfirst\nPart 2\ncafé\nPart 3\nsnow")
    val book = Book(bookUrl = source.path, name = source.name, originName = source.name,
        type = BookType.local or BookType.text, tocUrl = "^Part [0-9]+",
        charset = "ISO-8859-1", latestChapterTime = source.lastModified()).apply { setReverseToc(true) }
    val books = appDb.bookDao
    val chapters = appDb.bookChapterDao
    fun rows(item: Book) = chapters.getChapterList(item.bookUrl)
    fun body(item: Book, index: Int) = checkNotNull(BookHelp.getContent(item, rows(item)[index]))
    val moved = book.copy(bookUrl = target.path)
    books.insert(book)
    try {
        val initial = reloadLocalDirectory(book, book)
        assertEquals(listOf("Part 3", "Part 2", "Part 1"), rows(initial).map { it.title })
        check("café" !in body(initial, 1))
        check(book.totalChapterNum == 0)
        books.setGroups(book.bookUrl, 32L)
        val decoded = reloadLocalDirectory(initial, initial.copy(charset = "UTF-8"))
        check("café" in body(decoded, 1) && decoded.group == 32L)
        assertEquals("ISO-8859-1", initial.charset)
        check(runCatching { reloadLocalDirectory(initial, initial) }.isFailure)
        check(runCatching { reloadLocalDirectory(decoded, decoded.copy(charset = "invalid charset")) }.isFailure)
        check(runCatching { reloadLocalDirectory(decoded, decoded.copy(tocUrl = "[")) }.isFailure)
        check("café" in body(decoded, 1))

        val first = rows(decoded).first()
        BookHelp.saveText(decoded, first, "edited")
        BookHelp.setRemoveSameTitle(decoded, first, false)
        books.setTocPosition(book.bookUrl, 2, 17)
        val merged = reloadLocalDirectory(decoded, decoded.copy(tocUrl = "^Part [13]"))
        check(merged.durChapterIndex == 1 && merged.durChapterPos == 0)
        check("Part 2" in body(merged, 1))
        val refreshed = reloadLocalDirectory(merged, merged)
        assertEquals("edited", body(refreshed, 0))
        check(source.renameTo(target))
        val request = refreshed.copy(bookUrl = Uri.fromFile(target).toString())
        val unrelated = File(folder, "other.txt").apply { writeText("Part 1\nother book") }
        check(runCatching { reloadLocalDirectory(refreshed, refreshed.copy(bookUrl = unrelated.path)) }.isFailure)
        val occupied = moved.copy(name = moved.name + " occupied")
        books.insert(occupied)
        check(runCatching { reloadLocalDirectory(refreshed, request) }.isFailure)
        assertEquals(occupied.name, books.getBook(target.path)?.name)
        books.delete(occupied)
        val conflict = File(BookHelp.cachePath, moved.getFolderName())
        check(conflict.mkdir())
        check(runCatching { reloadLocalDirectory(refreshed, request) }.isFailure)
        check(books.has(source.path) && !books.has(target.path))
        assertEquals("edited", body(refreshed, 0))
        check(conflict.delete())
        val saved = reloadLocalDirectory(refreshed, request)
        check(!books.has(source.path) && books.has(target.path))
        check(rows(saved).all { it.bookUrl == target.path })
        assertEquals("edited", body(saved, 0))
        check(!BookHelp.removeSameTitle(saved, rows(saved).first()))
        check(runCatching { BookHelp.saveText(refreshed, first, "late") }.isFailure)
        check(!File(BookHelp.cachePath, book.getFolderName()).exists())
    } finally {
        BookHelp.clearCache(book)
        BookHelp.clearCache(moved)
        books.delete(book, moved)
        source.delete()
        folder.deleteRecursively()
    }

    val umd = File.createTempFile("local-toc", ".umd", root)
    val novel = Book(bookUrl = umd.path, name = umd.name, originName = umd.name,
        type = BookType.local or BookType.text).apply { setReverseToc(true) }
    try {
        val sample = UmdBook()
        sample.header.title = "UMD"
        sample.header.author = "author"
        sample.header.bookType = "novel"
        sample.cover.coverData = byteArrayOf(-1, -40, -1, -32, 0, 2, -1, -39)
        sample.chapters.addChapter("A", "alpha")
        sample.chapters.addChapter("B", "beta")
        umd.outputStream().use { sample.buildUmd(it); it.write(0) }
        books.insert(novel)
        val saved = refreshLocalDetails(novel)
        assertEquals(listOf("B", "A"), rows(saved).map { it.title })
        assertEquals("beta", body(saved, 0))
        assertEquals("alpha", body(saved, 1))
        assertEquals(novel.name, saved.name)
    } finally {
        books.delete(novel)
        File(LocalBook.getCoverPath(novel)).delete()
        umd.delete()
    }

    val pdf = File.createTempFile("local-toc", ".pdf", root)
    val pages = Book(bookUrl = pdf.path, name = pdf.name, originName = pdf.name,
        type = BookType.local or BookType.image).apply { setReverseToc(true) }
    fun writePages(count: Int) {
        PdfDocument().use { document ->
            repeat(count) { index ->
                val info = PdfDocument.PageInfo.Builder(128, 128, index + 1).create()
                document.finishPage(document.startPage(info))
            }
            pdf.outputStream().use { document.writeTo(it) }
        }
    }
    try {
        writePages(11)
        books.insert(pages)
        val initial = reloadLocalDirectory(pages, pages)
        assertEquals(listOf("pdf_1", "pdf_0"), rows(initial).map { it.url })
        check("src=\"10\"" in body(initial, 0) && "src=\"0\"" in body(initial, 1))
        writePages(1)
        val refreshed = reloadLocalDirectory(initial, initial)
        assertEquals("pdf_0", rows(refreshed).single().url)
        check("src=\"0\"" in body(refreshed, 0))
    } finally {
        books.delete(pages)
        File(LocalBook.getCoverPath(pages)).delete()
        pdf.delete()
    }
}
