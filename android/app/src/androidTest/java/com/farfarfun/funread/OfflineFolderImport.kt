package com.farfarfun.funread

import android.net.Uri
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.api.ImportRows
import com.farfarfun.funread.api.ImportServerEdit
import com.farfarfun.funread.api.addDownloadedFile
import com.farfarfun.funread.api.chooseImportServer
import com.farfarfun.funread.api.deleteLocalFiles
import com.farfarfun.funread.api.importFolder
import com.farfarfun.funread.api.importLocalFiles
import com.farfarfun.funread.api.importShelfNames
import com.farfarfun.funread.api.inImportRoot
import com.farfarfun.funread.api.removeImportServer
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.remote.RemoteBook
import com.farfarfun.funread.utils.FileDoc
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

internal fun checkFolderImport() = runBlocking(IO) {
    val previousServer = AppConfig.remoteServerId
    val previousStorage = AppConfig.defaultBookTreeUri
    val previousScript = AppConfig.bookImportFileName
    val name = "CIfolder${System.nanoTime()}"
    val dir = File(InstrumentationRegistry.getInstrumentation().targetContext.cacheDir, name)
    val root = dir.resolve("input")
    val target = dir.resolve("output")
    check(root.mkdirs() && target.mkdir())
    val url = "https://ci.invalid:8443/books/"
    val server = ImportServerEdit(null).save(name, url, "reader", "example")
    val dao = appDb.bookDao
    try {
        chooseImportServer(server)
        val edit = ImportServerEdit(server.id)
        val stale = ImportServerEdit(server.id)
        val changed = edit.save("updated", url, "reader", "changed")
        check(runCatching { stale.save("old", url, "reader", "old") }.isFailure)
        check(runCatching { removeImportServer(server) }.isFailure)
        check(runCatching { chooseImportServer(server) }.isFailure)
        check(ImportServerEdit(server.id).fields()["password"] == "changed")
        removeImportServer(changed)
        check(AppConfig.remoteServerId == -1L)
        check(runCatching { ImportServerEdit(server.id) }.isFailure)
        check(inImportRoot(url, "${url}雪/file.txt"))
        for (other in listOf("http://ci.invalid:8443/books/x", "https://ci.invalid/books/x",
            "https://else.invalid:8443/books/x", "${url}../other", "${url}folder%2Fetc")) {
            check(!inImportRoot(url, other))
        }

        val started = CountDownLatch(1)
        val release = CountDownLatch(1)
        val rows = ImportRows<String> { items, _ ->
            if (items.first() == "old") {
                started.countDown()
                check(release.await(10, TimeUnit.SECONDS))
            }
            items
        }
        rows.replace(listOf("old"))
        val sorted = async(IO) { rows.data.first() }
        check(started.await(10, TimeUnit.SECONDS))
        rows.replace(listOf("new"))
        release.countDown()
        check(sorted.await() == listOf("new"))

        AppConfig.defaultBookTreeUri = Uri.fromFile(target).toString()
        AppConfig.bookImportFileName = null
        val nested = root.resolve("nested").also { check(it.mkdir()) }
        val book = root.resolve("${name}Book.txt").apply { writeText("original") }
        val child = nested.resolve("${name}Child.txt").apply { writeText("first") }
        root.resolve(".hidden.txt").writeText("ignore")
        nested.resolve("ignored.bin").writeText("ignore")
        val folder = FileDoc.fromFile(root)
        check(importFolder(folder, false).first().map { it.name }.toSet() == setOf(book.name, nested.name))
        val all = withTimeout(10000L) { importFolder(folder, true).toList().flatten() }
        check(all.map { it.file.uri }.toSet() == setOf(Uri.fromFile(book), Uri.fromFile(child)))
        val doc = FileDoc.fromFile(book)
        val added = List(2) { async(IO) { importLocalFiles(listOf(doc)) } }.awaitAll()
        check(added.all { it == setOf(doc.uri) })
        checkNotNull(dao.getBook(book.path)).apply { durChapterPos = 28; dao.update(this) }
        appDb.bookChapterDao.insert(BookChapter(bookUrl = book.path, url = "first", title = "1"))
        check(importLocalFiles(listOf(doc)) == setOf(doc.uri))
        check(dao.getBook(book.path)?.durChapterPos == 28 && appDb.bookChapterDao.getChapterCount(book.path) == 1)
        val duplicate = nested.resolve(book.name).apply { writeText("other") }
        check(importLocalFiles(listOf(FileDoc.fromFile(duplicate))).isEmpty())
        check(dao.getBook(book.path)?.durChapterPos == 28 && dao.getBook(duplicate.path) == null)
        val old = FileDoc.fromFile(child)
        child.appendText("new")
        check(deleteLocalFiles(listOf(old, doc, folder)).isEmpty())
        check(book.isFile && child.readText() == "firstnew")

        val archive = root.resolve("${name}Archive.zip")
        val entries = listOf("${name}First.txt", "${name}Second.txt")
        ZipOutputStream(archive.outputStream()).use { out ->
            for (entry in entries) {
                out.putNextEntry(ZipEntry(entry))
                out.write(entry.toByteArray())
                out.closeEntry()
            }
        }
        val conflict = target.resolve(entries.last()).apply { writeText("keep") }
        val zip = FileDoc.fromFile(archive)
        check(importLocalFiles(listOf(zip)).isEmpty())
        check(!target.resolve(entries.first()).exists() && conflict.readText() == "keep")
        check(conflict.delete())
        check(importLocalFiles(listOf(zip)) == setOf(zip.uri))
        check(importShelfNames().containsAll(entries + archive.name))

        val remote = RemoteBook("${name}Remote.txt", "$url$name.txt", 0, 0, "txt")
        val origin = BookType.webDavTag + remote.path
        val saved = target.resolve(remote.filename)
        var valid = true
        suspend fun download(text: String, replace: Boolean, validate: () -> Unit = {}) {
            addDownloadedFile(remote, origin, replace, validate) { text.byteInputStream() }
        }
        check(runCatching {
            addDownloadedFile(remote, origin, false, { check(valid) }) {
                valid = false
                "late".byteInputStream()
            }
        }.isFailure)
        check(!saved.exists())
        download("first", false)
        checkNotNull(dao.getBook(saved.path)).apply { durChapterPos = 46; dao.update(this) }
        check(runCatching { download("second", false) }.isFailure)
        check(runCatching { download("stale", true) { check(saved.readText() != "stale") } }.isFailure)
        check(saved.readText() == "first" && dao.getBook(saved.path)?.durChapterPos == 46)
        download("second", true)
        check(saved.readText() == "second" && dao.getBook(saved.path)?.durChapterPos == 46)
    } finally {
        AppConfig.remoteServerId = previousServer
        AppConfig.defaultBookTreeUri = previousStorage
        AppConfig.bookImportFileName = previousScript
        appDb.serverDao.delete(server)
        dao.all.filter { it.bookUrl.startsWith(dir.path + File.separator) }.forEach { dao.delete(it) }
        dir.deleteRecursively()
    }
}
