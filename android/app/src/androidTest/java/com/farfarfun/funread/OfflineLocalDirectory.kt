package com.farfarfun.funread

import android.graphics.pdf.PdfDocument
import android.net.Uri
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.api.authorizedLocalBook
import com.farfarfun.funread.api.reloadLocalDirectory
import com.farfarfun.funread.api.refreshLocalDetails
import com.farfarfun.funread.api.shelfFile
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.isLocalModified
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.localBook.BaseLocalBookParse
import com.farfarfun.funread.model.localBook.EpubFile
import com.farfarfun.funread.model.localBook.LocalBook
import com.farfarfun.funread.model.localBook.ParsedDocument
import com.farfarfun.funread.model.localBook.TextFile
import com.farfarfun.funread.model.localBook.linkDocument
import com.farfarfun.funread.model.localBook.pdfPages
import com.farfarfun.funread.model.localBook.readTextBytes
import com.farfarfun.funread.model.localBook.seekTextBytes
import com.farfarfun.funread.model.localBook.textRuleHits
import com.farfarfun.funread.model.localBook.validUmdDirectory
import com.farfarfun.funread.api.requireUnchanged
import com.farfarfun.funread.utils.readBytes
import com.farfarfun.funread.utils.toRequestBody
import com.farfarfun.funread.utils.writeBytes
import com.farfarfun.funread.utils.FileDoc
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import java.io.ByteArrayInputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.io.RandomAccessFile
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

internal fun checkLocalDirectories() = runBlocking {
    val root = InstrumentationRegistry.getInstrumentation().targetContext.cacheDir
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val shared = File.createTempFile("分享-", ".txt", root)
    try {
        val uri = androidx.core.content.FileProvider.getUriForFile(
            context, com.farfarfun.funread.constant.AppConst.authority, shared)
        val bytes = ByteArray(32771) { (it * 37).toByte() }
        for (data in listOf(bytes, byteArrayOf(1, 2), byteArrayOf())) {
            check(uri.writeBytes(context, data))
            val file = FileDoc.fromUri(uri, false)
            check(!file.isDir && file.name == shared.name && file.size == data.size.toLong())
            file.requireUnchanged()
            check(uri.readBytes(context).contentEquals(data))
            val upload = uri.toRequestBody()
            assertEquals(data.size.toLong(), upload.contentLength())
            val buffer = okio.Buffer()
            upload.writeTo(buffer)
            check(buffer.readByteArray().contentEquals(data))
            shared.appendText("changed")
            check(runCatching { file.requireUnchanged() }.isFailure)
        }
    } finally {
        shared.delete()
    }
    checkEpub(root)
    checkDocumentRanges()
    checkTextRanges(root)
    checkArchiveRecovery(root)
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
        check(runCatching { authorizedLocalBook(refreshed, Uri.fromFile(folder)) }.isFailure)
        check(runCatching { reloadLocalDirectory(refreshed, request) }.isFailure)
        assertEquals(occupied.name, books.getBook(target.path)?.name)
        books.delete(occupied)
        val authorized = authorizedLocalBook(refreshed, Uri.fromFile(folder))
        check(authorized.bookUrl == target.path && books.has(source.path) && !books.has(target.path))
        val conflict = File(BookHelp.cachePath, moved.getFolderName())
        check(conflict.mkdir())
        check(runCatching { reloadLocalDirectory(refreshed, request) }.isFailure)
        check(books.has(source.path) && !books.has(target.path))
        assertEquals("edited", body(refreshed, 0))
        check(conflict.delete())
        val saved = reloadLocalDirectory(refreshed, authorized)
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
    val external = File.createTempFile("original", ".jpg", root).apply { writeText("keep") }
    val novel = Book(bookUrl = umd.path, name = umd.name, originName = umd.name,
        type = BookType.local or BookType.text, coverUrl = external.path).apply { setReverseToc(true) }
    try {
        InstrumentationRegistry.getInstrumentation().context.assets.open("reverse.umd").use { input ->
            umd.outputStream().use { input.copyTo(it) }
        }
        books.insert(novel)
        val saved = refreshLocalDetails(novel)
        assertEquals(listOf("B", "A"), rows(saved).map { it.title })
        assertEquals("beta", body(saved, 0))
        assertEquals("alpha", body(saved, 1))
        assertEquals(novel.name, saved.name)
        check(saved.coverUrl == external.path && external.readText() == "keep")
    } finally {
        books.delete(novel)
        File(LocalBook.getCoverPath(novel)).delete()
        external.delete()
        umd.delete()
    }

    val pdf = File.createTempFile("local-toc", ".pdf", root)
    val pages = Book(bookUrl = pdf.path, name = pdf.name, originName = pdf.name,
        type = BookType.local or BookType.image).apply { setReverseToc(true) }
    fun writePages(count: Int) {
        val document = PdfDocument()
        try {
            repeat(count) { index ->
                val info = PdfDocument.PageInfo.Builder(128, 128, index + 1).create()
                document.finishPage(document.startPage(info))
            }
            pdf.outputStream().use { document.writeTo(it) }
        } finally {
            document.close()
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
        LocalBook.clearParsers()
        books.delete(pages)
        File(LocalBook.getCoverPath(pages)).delete()
        pdf.delete()
    }
}

private fun checkEpub(root: File) {
    val file = File.createTempFile("book", ".epub", root)
    try {
        ZipOutputStream(file.outputStream()).use { zip ->
            fun item(path: String, text: String) {
                zip.putNextEntry(ZipEntry(path))
                zip.write(text.toByteArray())
                zip.closeEntry()
            }
            item("META-INF/container.xml", """<container><rootfiles><rootfile full-path="Book/book.opf"/></rootfiles></container>""")
            item("Book/book.opf", """<package xmlns:dc="http://purl.org/dc/elements/1.1/">
              <metadata><dc:title>书名</dc:title><dc:creator>作者</dc:creator></metadata>
              <manifest><item id="toc" href="toc.ncx"/><item id="text" href="Text/雪+1.xhtml"/></manifest>
              <spine toc="toc"><itemref idref="text"/></spine></package>""")
            item("Book/toc.ncx", """<ncx><navMap>
              <navPoint><navLabel><text>开始</text></navLabel><content src="Text/雪+1.xhtml#a"/></navPoint>
              <navPoint><navLabel><text>结束</text></navLabel><content src="Text/雪+1.xhtml#b"/></navPoint>
              </navMap></ncx>""")
            item("Book/Text/雪+1.xhtml", """<html><body><p id="a">上半部分</p><img src="../a+1.png"/>
                <p id="b">下半部分</p></body></html>""")
            item("Book/a+1.png", "picture")
        }
        val book = Book(bookUrl = file.path, originName = file.name, type = BookType.local or BookType.text)
        EpubFile(book).use { epub ->
            epub.upBookInfo()
            assertEquals("书名", book.name)
            assertEquals("作者", book.author)
            val chapters = epub.getChapterList()
            assertEquals(listOf("开始", "结束"), chapters.map { it.title })
            assertEquals("Book/Text/雪+1.xhtml#a", chapters.first().url)
            val first = checkNotNull(epub.getContent(chapters.first()))
            check("上半部分" in first && "下半部分" !in first && "Book/a+1.png" in first)
            check("下半部分" in checkNotNull(epub.getContent(chapters.last())))
            check(epub.getContent(BookChapter(url = "Book/missing.xhtml")) == null)
            val all = checkNotNull(epub.getContent(BookChapter(url = "Book/Text/雪+1.xhtml")))
            check("上半部分" in all && "下半部分" in all)
            assertEquals("picture", epub.getImage("Book/a+1.png")?.use { it.readBytes().decodeToString() })
        }
    } finally {
        file.delete()
    }
}

private fun checkDocumentRanges() {
    check(pdfPages(11, 1, 10).contentEquals(intArrayOf(10, 11)))
    check(pdfPages(12, Int.MAX_VALUE, 10) == null)
    check(validUmdDirectory(intArrayOf(0, 0, 2), 3, 6, 6))
    check(!validUmdDirectory(intArrayOf(0, 4, 2), 3, 6, 6))
    check(!validUmdDirectory(intArrayOf(0, 4), 2, 4, 6))
    check(textRuleHits(intArrayOf(1004, 1005, 1006, 1008), 4, 4).contentEquals(intArrayOf(1, 1008)))
    val entries = linkDocument(arrayListOf(BookChapter(url = "a", isVolume = true),
        BookChapter(url = "a"), BookChapter(url = "b#end", startFragmentId = "end")), mobi = false)
    check(entries.first().getVariable("nextUrl") == "b#end" && entries.first().endFragmentId == "end")
    val mobi = linkDocument(arrayListOf(BookChapter(url = "0:filepos:9", isVolume = true),
        BookChapter(url = "1:filepos:9")), mobi = true)
    check(mobi.first().url == "skip:0:filepos:9" && mobi.first().getVariable("nextUrl") == "1:filepos:9")

    var closed = 0
    val source = Book(bookUrl = "first")
    val reader = object : BaseLocalBookParse({ book ->
        object : ParsedDocument(book) {
            override fun upBookInfo() = Unit
            override fun getChapterList(): ArrayList<BookChapter> = error("bad document")
            override fun getContent(chapter: BookChapter) = book.bookUrl
            override fun getImage(href: String) = href.byteInputStream()
            override fun close() { closed++ }
        }
    }) {}
    val image = checkNotNull(reader.getImage(source, "cover"))
    check(runCatching { reader.getChapterList(source) }.isFailure && closed == 1)
    check(reader.getContent(source.copy(bookUrl = "next"), BookChapter()) == "next" && closed == 1)
    check(image.bufferedReader().use { it.readText() } == "cover" && closed == 2)
    image.close()
    reader.clear()
    reader.clear()
    check(closed == 3)
}

private fun checkTextRanges(root: File) {
    val stream = object : ByteArrayInputStream("tiny reads".toByteArray()) {
        override fun available() = 0
        override fun skip(n: Long) = 0L
        override fun read(b: ByteArray, off: Int, len: Int) = super.read(b, off, minOf(len, 2))
    }
    val bytes = ByteArray(12)
    stream.seekTextBytes(5)
    check(stream.readTextBytes(bytes, 1, 10) == 5)
    assertEquals("reads", String(bytes, 1, 5))
    check(runCatching { stream.seekTextBytes(1) }.isFailure)

    val file = File.createTempFile("toc#雪", ".txt", root)
    val book = Book(bookUrl = file.path, originName = file.name, name = file.name, tocUrl = "^Part [0-9]",
        type = BookType.local or BookType.text, charset = "UTF-8")
    try {
        val beginning = "\uFEFF前言😀\nPart 1\n\nPart 2"
        val body = "\n" + "segment 中文\n".repeat(42000)
        file.writeText(beginning + body + "Part 3\nlast")
        book.latestChapterTime = file.lastModified()
        book.setSplitLongChapter(false)
        val rows = LocalBook.getChapterList(book)
        assertEquals(listOf("前言", "Part 1", "Part 2", "Part 3"), rows.map { it.title })
        check(rows.first().start == 3L && rows[1].isVolume && !rows[2].isVolume)
        val last = (beginning + body).toByteArray().size.toLong()
        check(rows[2].end == last && rows[3].start == last && rows.last().end == file.length())
        check(LocalBook.getContent(book, rows[2], true)?.endsWith("segment 中文\n") == true)
        book.setSplitLongChapter(true)
        val parts = LocalBook.getChapterList(book)
        check(parts[2].start == parts[2].end && parts[3].title == "Part 2(1)")
        check(parts[3].start == beginning.toByteArray().size.toLong())
        check(parts.drop(3).zipWithNext().all { (a, b) -> a.end == b.start })
        check(parts.last().start == last)

        val boundary = 8L * 1024 * 1024
        RandomAccessFile(file, "rw").use {
            it.setLength(0L)
            it.writeBytes("A")
            it.seek(boundary - 1)
            it.writeBytes("XYZ")
        }
        val parser = TextFile(book)
        fun text(start: Long, end: Long) = parser.getContent(BookChapter(title = "_", start = start, end = end))
        assertEquals("A", text(0L, 1L))
        assertEquals("YZ", text(boundary, boundary + 2))
        assertEquals("XYZ", text(boundary - 1, boundary + 2))
        check(runCatching { text(boundary, boundary + 3) }.isFailure)
        assertEquals("XYZ", text(boundary - 1, boundary + 2))
    } finally {
        TextFile.clear()
        file.delete()
    }
}

private suspend fun checkArchiveRecovery(root: File) {
    val oldFolder = AppConfig.defaultBookTreeUri
    val dir = File(root, "restore-${System.nanoTime()}")
    check(dir.mkdir())
    val archive = File(dir, "fixture.zip")
    val target = File(dir, "${dir.name}.txt")
    val moved = File(dir, "new/${target.name}")
    val source = Book(bookUrl = File(root, target.name).path, name = target.name,
        originName = target.name, origin = "${BookType.localTag}::${archive.name}",
        type = BookType.local or BookType.text or BookType.archive, tocUrl = "^Part 1", charset = "UTF-8")
    val expected = "Part 1\n正文😀"
    val row = BookChapter(bookUrl = source.bookUrl, url = "old", title = "Part 1",
        start = 0L, end = expected.toByteArray().size.toLong())
    val books = appDb.bookDao
    val chapters = appDb.bookChapterDao
    try {
        AppConfig.defaultBookTreeUri = Uri.fromFile(dir).toString()
        ZipOutputStream(archive.outputStream()).use { zip ->
            for (entry in listOf("other/${target.name}", target.name)) {
                zip.putNextEntry(ZipEntry(entry))
                zip.write((if (entry == target.name) expected else "wrong").toByteArray())
                zip.closeEntry()
            }
        }
        books.insert(source)
        chapters.insert(row)
        BookHelp.saveText(source, row, "edited")
        assertEquals(expected, LocalBook.getBookInputStream(source).bufferedReader().use { it.readText() })
        check(source.isLocalModified() && books.has(source.bookUrl) && !books.has(target.path))
        assertEquals("edited", BookHelp.getContent(source, row))
        val restored = reloadLocalDirectory(source, source)
        assertEquals(target.path, restored.bookUrl)
        assertEquals("edited", BookHelp.getContent(restored, chapters.getChapterList(target.path).single()))

        val remote = restored.copy(type = BookType.local or BookType.text)
        val broken = object : InputStream() {
            override fun read(): Int = throw IOException("interrupted")
        }
        check(runCatching { LocalBook.restoreBookFile(remote, broken) }.isFailure)
        val other = remote.copy(bookUrl = source.bookUrl)
        check(runCatching { LocalBook.restoreBookFile(other, "unrelated".byteInputStream()) }.isFailure)
        assertEquals(expected, target.readText())
        check(moved.parentFile!!.mkdir() && target.renameTo(moved))
        assertEquals(expected, LocalBook.getBookInputStream(restored).bufferedReader().use { it.readText() })
        check(!target.exists())
        val reopened = checkNotNull(shelfFile(target.name, FileDoc.fromFile(moved)))
        check(!books.has(target.path) && books.has(moved.path))
        assertEquals("edited", BookHelp.getContent(reopened, chapters.getChapterList(moved.path).single()))
    } finally {
        AppConfig.defaultBookTreeUri = oldFolder
        for (item in listOf(source, source.copy(bookUrl = target.path), source.copy(bookUrl = moved.path))) {
            BookHelp.clearCache(item)
            books.delete(item)
        }
        dir.deleteRecursively()
    }
}
