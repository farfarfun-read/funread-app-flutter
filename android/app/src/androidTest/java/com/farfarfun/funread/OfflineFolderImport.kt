package com.farfarfun.funread

import android.net.Uri
import android.os.ParcelFileDescriptor
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.api.ImportRows
import com.farfarfun.funread.api.importServer
import com.farfarfun.funread.api.ImportServerEdit
import com.farfarfun.funread.api.StoredBookRemote
import com.farfarfun.funread.api.addDownloadedFile
import com.farfarfun.funread.api.authorizedLocalBook
import com.farfarfun.funread.api.chooseImportServer
import com.farfarfun.funread.api.deleteLocalFiles
import com.farfarfun.funread.api.importFolder
import com.farfarfun.funread.api.importLocalFiles
import com.farfarfun.funread.api.importShelfNames
import com.farfarfun.funread.api.inImportRoot
import com.farfarfun.funread.api.movedLocalFile
import com.farfarfun.funread.api.publishExports
import com.farfarfun.funread.api.remoteBookDestination
import com.farfarfun.funread.api.removeImportServer
import com.farfarfun.funread.api.saveBookUpload
import com.farfarfun.funread.api.shelfArchiveEntry
import com.farfarfun.funread.api.shelfFile
import com.farfarfun.funread.api.storeBookStream
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.book.isArchive
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.analyzeRule.CustomUrl
import com.farfarfun.funread.model.localBook.LocalBook
import com.farfarfun.funread.model.remote.RemoteBook
import com.farfarfun.funread.utils.FileDoc
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlin.coroutines.EmptyCoroutineContext

internal fun checkFolderImport() = runBlocking(IO) {
    checkSystemDownloads()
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
        val originUrl = CustomUrl("${url}sample.txt").putAttribute("serverID", server.id).toString()
        val location = StoredBookRemote(originUrl)
        location.requireCurrent()
        check(runCatching { StoredBookRemote(originUrl.replace("ci.invalid", "else.invalid")) }.isFailure)
        check(runCatching { remoteBookDestination(url, "../other.txt") }.isFailure)
        check(remoteBookDestination(url, "a#b?.txt") == "${url}a%23b%3F.txt")
        val revision = appDb.revision("servers")
        check(importServer(server.id, revision)?.name == server.name)
        val edit = ImportServerEdit(server.id)
        val stale = ImportServerEdit(server.id)
        val changed = edit.save("updated", url, "reader", "changed")
        check(importServer(server.id, revision) == null)
        check(runCatching { location.requireCurrent() }.isFailure)
        check(runCatching { stale.save("old", url, "reader", "old") }.isFailure)
        check(runCatching { removeImportServer(server) }.isFailure)
        check(runCatching { chooseImportServer(server) }.isFailure)
        check(ImportServerEdit(server.id).fields()["password"] == "changed")
        removeImportServer(changed)
        check(runCatching { StoredBookRemote(originUrl) }.isFailure)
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
        val opened = LocalBook.importFile(doc.uri)
        check(opened.durChapterPos == 28 && appDb.bookChapterDao.getChapterCount(book.path) == 1)
        check(importLocalFiles(listOf(doc)) == setOf(doc.uri))
        check(dao.getBook(book.path)?.durChapterPos == 28 && appDb.bookChapterDao.getChapterCount(book.path) == 1)
        val duplicate = nested.resolve(book.name).apply { writeText("other") }
        check(runCatching { movedLocalFile(opened, listOf(root.path)) }.isFailure)
        check(movedLocalFile(opened, listOf(nested.path)) == Uri.fromFile(duplicate))
        LocalBook.deleteBook(opened, true)
        check(book.readText() == "original")
        val replacedByFolder = opened.copy(bookUrl = nested.path, originName = nested.name, coverUrl = child.path)
        LocalBook.deleteBook(replacedByFolder, true)
        check(nested.isDirectory && child.readText() == "first" && duplicate.readText() == "other")
        check(runCatching { LocalBook.importFile(Uri.fromFile(duplicate)) }.isFailure)
        check(runCatching { shelfFile(book.name, FileDoc.fromFile(duplicate)) }.isFailure)
        check(runCatching { authorizedLocalBook(opened, Uri.fromFile(target)) }.isFailure)
        check(authorizedLocalBook(opened, Uri.fromFile(root)).bookUrl == book.path)
        check(runCatching { authorizedLocalBook(opened.copy(bookUrl = duplicate.path), Uri.fromFile(root)) }.isFailure)
        duplicate.writeText("")
        check(runCatching { authorizedLocalBook(opened, Uri.fromFile(nested)) }.isFailure)
        duplicate.writeText("other")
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
        check(runCatching { LocalBook.importArchiveFile(zip.uri) }.isFailure)
        check(!target.resolve(entries.first()).exists() && conflict.readText() == "keep")
        check(importLocalFiles(listOf(zip)).isEmpty())
        check(!target.resolve(entries.first()).exists() && conflict.readText() == "keep")
        check(conflict.delete())
        check(importLocalFiles(listOf(zip)) == setOf(zip.uri))
        check(importShelfNames().containsAll(entries + archive.name))
        checkStreamImport(target, name, opened)
        checkSelectedEntry(target, name)
        checkExportWrites(root, book)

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

private fun checkStreamImport(folder: File, name: String, original: Book) {
    val dao = appDb.bookDao
    val file = folder.resolve("${name}Upload.txt")
    val online = original.copy(name = "${name}Source", author = "author", intro = "summary")
    val broken = object : InputStream() {
        var closed = false
        override fun read(): Int = throw IOException("interrupted")
        override fun close() { closed = true }
    }
    check(runCatching { storeBookStream(broken, file.name, importBook = true) }.isFailure)
    check(broken.closed && !file.exists())
    check(runCatching { storeBookStream("x".byteInputStream(), "../${file.name}", importBook = true) }.isFailure)
    check(runCatching {
        storeBookStream("wrong".byteInputStream(), file.name, importBook = true, online = original)
    }.isFailure)
    check(!file.exists() && dao.getBook(original.bookUrl)?.durChapterPos == 28)
    val job = Job()
    check(runCatching {
        storeBookStream("cancel".byteInputStream(), file.name, importBook = true, context = job) {
            if (file.exists()) job.cancel()
        }
    }.isFailure)
    check(!file.exists() && !dao.has(file.path))
    val imported = checkNotNull(storeBookStream("original".byteInputStream(), file.name,
        importBook = true, online = online).second)
    val stored = checkNotNull(dao.getBook(file.path))
    check(stored.name == online.name && stored.author == online.author && stored.intro == online.intro)
    dao.setTocPosition(file.path, 0, 38)
    val repeated = storeBookStream("original".byteInputStream(), file.name, importBook = true)
    check(repeated.first == Uri.fromFile(file) && repeated.second?.durChapterPos == 38)
    check(repeated.second?.name == online.name)
    check(runCatching { storeBookStream("overwrite".byteInputStream(), file.name, importBook = true) }.isFailure)
    check(runCatching {
        storeBookStream("partial".byteInputStream(), file.name, owner = imported) {
            check(file.readText() != "partial")
        }
    }.isFailure)
    check(file.readText() == "original")
    dao.delete(imported)
    check(runCatching { LocalBook.restoreBookFile(imported, "late".byteInputStream()) }.isFailure)
    check(file.readText() == "original")
    val reopened = storeBookStream("original".byteInputStream(), file.name, importBook = true)
    check(reopened.second?.bookUrl == file.path && dao.has(file.path))
}

private suspend fun checkSelectedEntry(folder: File, name: String) {
    val archive = folder.resolve("${name}Selected.zip")
    val member = "${name}Member.txt"
    val nested = "nested/$member"
    val saved = folder.resolve("${name}Renamed.txt")
    ZipOutputStream(archive.outputStream()).use { stream ->
        for (entry in listOf(member, nested)) {
            stream.putNextEntry(ZipEntry(entry))
            stream.write(entry.toByteArray())
            stream.closeEntry()
        }
    }
    val zip = FileDoc.fromFile(archive)
    check(LocalBook.saveBookFile(archive.inputStream(), archive.name) == zip.uri)
    check(runCatching { LocalBook.saveBookFile("other".byteInputStream(), archive.name) }.isFailure)
    val imported = LocalBook.importArchiveFile(zip.uri, saved.name) { it == nested }.single()
    check(saved.readText() == nested && saved.delete())
    check(shelfArchiveEntry(zip, member) == null)
    val stored = checkNotNull(shelfArchiveEntry(zip, nested))
    check(stored.bookUrl == imported.bookUrl)
    check(LocalBook.getBookInputStream(stored).bufferedReader().use { it.readText() } == nested)
    check(saved.delete())
    val restored = ParcelFileDescriptor.AutoCloseInputStream(LocalBook.getBookDescriptor(stored))
    check(restored.bufferedReader().use { it.readText() } == nested)
    val original = archive.readBytes()
    check(runCatching { LocalBook.restoreBookFile(stored, "broken archive".byteInputStream()) }.isFailure)
    check(original.contentEquals(archive.readBytes()) && saved.readText() == nested)
    val url = "https://ci.invalid/books/${saved.name}"
    var current = true
    check(runCatching { saveBookUpload(stored, url, { check(current) }) { current = false } }.isFailure)
    val dao = appDb.bookDao
    check(dao.getBook(saved.path)?.origin == stored.origin)
    val updated = saveBookUpload(stored, url, {}) {
        check(it.toString() == saved.path)
        dao.setTocPosition(saved.path, 0, 17)
    }
    check(!updated.isArchive && updated.origin == BookType.webDavTag + url)
    check(dao.getBook(saved.path)?.durChapterPos == 17)
    var sent = false
    check(runCatching { saveBookUpload(stored, url, {}) { sent = true } }.isFailure && !sent)
}

private fun checkExportWrites(folder: File, book: File) {
    val staging = folder.resolve("exports").also { check(it.mkdir()) }
    val path = Uri.fromFile(folder).toString()
    val first = staging.resolve("part1.txt").apply { writeText("updated") }
    val second = staging.resolve("part2.txt").apply { writeText("new") }
    val duplicate = staging.resolve("copy").also { check(it.mkdir()) }
        .resolve(first.name).apply { writeText("duplicate") }
    val occupied = staging.resolve(book.name).apply { writeText("unrelated") }
    val badName = staging.resolve("bad\\name.txt").apply { writeText("bad") }
    val old = folder.resolve(first.name).apply { writeText("old") }
    val created = folder.resolve(second.name)
    val batch = listOf(first, second)
    val context = EmptyCoroutineContext
    fun unchanged() {
        check(old.readText() == "old" && !created.exists())
        check(book.readText() == "original" && appDb.bookDao.getBook(book.path)?.durChapterPos == 28)
        check(appDb.bookChapterDao.getChapterCount(book.path) == 1)
    }
    for (invalid in listOf(duplicate, badName, occupied, staging.resolve("missing.txt"))) {
        check(runCatching { publishExports(path, batch + invalid, context) {} }.isFailure)
        unchanged()
    }
    // Fail only at the final check, after both the replacement and the new file were published.
    check(runCatching { publishExports(path, batch, context) { check(!created.exists()) } }.isFailure)
    unchanged()
    val job = Job()
    val canceled = runCatching {
        publishExports(path, batch, job) { if (old.readText() == "updated") job.cancel() }
    }
    check(canceled.exceptionOrNull() is CancellationException)
    unchanged()
    val image = staging.resolve("chapter.jpg").apply { writeText("image") }
    val images = mapOf(image to listOf("images", "第一章"))
    val target = folder.resolve("images/第一章/chapter.jpg")
    check(runCatching { publishExports(folder.path, batch, context, images) { check(!created.exists()) } }.isFailure)
    check(!target.exists())
    unchanged()
    val output = publishExports(folder.path, batch, context, images) {}
    check(target.readText() == "image")
    check(output.map { it.toString() } == listOf(old.path, created.path))
    check(old.readText() == "updated" && created.readText() == "new")
}
