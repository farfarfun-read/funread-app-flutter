package com.farfarfun.funread

import android.app.ActivityManager
import android.content.Intent
import android.os.SystemClock
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.constant.IntentAction
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.service.ExportBookService
import java.util.zip.ZipFile
import kotlin.io.path.createTempDirectory
import org.junit.Assert.assertEquals

// Run while CacheActivity is visible, as when starting an export from its menu.
internal fun offlineExport(): String {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    check(!AppConfig.exportToWebDav)
    val book = Book(bookUrl = "https://export.invalid/fixture", name = "CI Export",
        author = "Snow", intro = "<p>离线简介</p>", origin = "https://export.invalid",
        type = BookType.text, totalChapterNum = 5)
    val chapters = Array(5) { i ->
        BookChapter(bookUrl = book.bookUrl, index = i, title = "Part ${i + 1}",
            url = "${book.bookUrl}/$i", isVip = i == 1)
    }
    val directory = createTempDirectory(context.cacheDir.toPath(), "offline-export").toFile()
    fun export(type: String, split: Boolean = false) {
        val intent = Intent(context, ExportBookService::class.java).apply {
            action = IntentAction.start
            putExtra("bookUrl", book.bookUrl)
            putExtra("exportType", type)
            putExtra("exportPath", directory.absolutePath)
            if (split) {
                putExtra("epubSize", 2)
                putExtra("epubScope", "4,1-2,2,6-8")
            }
        }
        val service = checkNotNull(context.startService(intent))
        val manager = checkNotNull(context.getSystemService(ActivityManager::class.java))
        val deadline = SystemClock.elapsedRealtime() + 20000
        while (SystemClock.elapsedRealtime() < deadline) {
            SystemClock.sleep(100)
            val files = directory.listFiles().orEmpty().filter { it.extension == type }
            // Both APKs can still reject another request for this book after the file becomes readable.
            @Suppress("DEPRECATION")
            if (manager.getRunningServices(Int.MAX_VALUE).any { it.service == service }) continue
            if (type == "txt") {
                val file = files.singleOrNull() ?: continue
                if ("段落5" in file.readText(charset(AppConfig.exportCharset))) return
            } else if (files.size == (if (split) 2 else 1) && files.all { file ->
                    try {
                        ZipFile(file).use { it.size() > 0 }
                    } catch (_: java.io.IOException) {
                        false
                    }
                }) return
        }
        error("Export $type failed: ${directory.list()?.toList()}")
    }
    try {
        appDb.bookDao.insert(book)
        appDb.bookChapterDao.insert(*chapters)
        for (chapter in chapters) BookHelp.saveText(book, chapter, "段落${chapter.index + 1}😀")
        export("txt")
        val txt = directory.listFiles()!!.single { it.extension == "txt" }
        val text = txt.readText(charset(AppConfig.exportCharset))
        check("离线简介" in text && "段落5" in text)
        val result = StringBuilder().appendLine(txt.name).appendLine(text)
        export("epub", split = true)
        val volumes = directory.listFiles()!!.filter { it.extension == "epub" }.sortedBy { it.name }
        assertEquals(2, volumes.size)
        val expected = listOf(listOf(1, 2), listOf(4))
        for ((i, volume) in volumes.withIndex()) {
            result.appendLine(volume.name)
            ZipFile(volume).use { zip ->
                val entries = zip.entries().asSequence().filter { "/chapter_" in it.name }.sortedBy { it.name }.toList()
                assertEquals(expected[i].size, entries.size)
                for ((j, entry) in entries.withIndex()) {
                    val html = zip.getInputStream(entry).bufferedReader().use { it.readText() }
                    check("段落${expected[i][j]}" in html)
                    result.appendLine(entry.name).appendLine(html)
                }
            }
        }
        volumes.forEach { check(it.delete()) }
        BookHelp.delContent(book, chapters[0])
        BookHelp.delContent(book, chapters[2])
        chapters[0].isVolume = true
        appDb.bookChapterDao.insert(chapters[0])
        export("epub")
        val whole = directory.listFiles()!!.single { it.extension == "epub" }
        result.appendLine(whole.name)
        ZipFile(whole).use { zip ->
            val entries = zip.entries().asSequence().filter { "/chapter_" in it.name }.sortedBy { it.name }.toList()
            assertEquals(5, entries.size)
            for ((i, entry) in entries.withIndex()) {
                val html = zip.getInputStream(entry).bufferedReader().use { it.readText() }
                val heading = """<h2 class="head"><span class="chapter-sequence-number">Part</span><br />${i + 1}</h2>"""
                check(heading in html && "🔒" !in html) { "${entry.name}: $html" }
                when (i) {
                    0 -> check("null" !in html && "段落1" !in html)
                    2 -> check("null" in html)
                    else -> check("段落${i + 1}" in html)
                }
                result.appendLine(entry.name).appendLine(html)
            }
        }
        return result.toString()
    } finally {
        BookHelp.clearCache(book)
        appDb.bookDao.delete(book)
        directory.deleteRecursively()
    }
}
