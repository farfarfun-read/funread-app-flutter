package com.farfarfun.funread.api

import com.farfarfun.funread.constant.AppPattern.FileKind
import com.farfarfun.funread.constant.AppPattern.fileKind
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.help.book.addType
import com.farfarfun.funread.help.book.archiveName
import com.farfarfun.funread.help.book.isArchive
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.book.removeLocalUriCache
import com.farfarfun.funread.help.book.removeType
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.localBook.LocalBook
import com.farfarfun.funread.model.remote.RemoteBook
import com.farfarfun.funread.utils.ArchiveUtils
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.FileUtils
import com.farfarfun.funread.utils.find
import com.farfarfun.funread.utils.openInputStream
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import splitties.init.appCtx
import java.io.File
import java.io.InputStream
import java.util.UUID
import java.util.concurrent.Callable

// A second picker can be open while a batch is importing or deleting files.
private val folderWrites = Mutex()

private fun FileDoc.requireUnchanged() {
    check(!isDir && (asFile()?.isFile ?: (asDocumentFile()?.isFile == true)) &&
        this == FileDoc.fromUri(uri, false)) { "文件已变更，请刷新 $name" }
}

private fun FileDoc.owner(): Book? {
    val direct = editedBook(toString())
    val alias = if (uri.scheme == "file") editedBook(uri.toString()) else null
    check(direct == null || alias == null) { "文件地址已被其他书籍使用" }
    val row = direct ?: alias
    if (row != null) check(row.isLocal && row.originName == name) { "文件地址已被其他书籍使用" }
    return row
}

private fun FileDoc.lookup(name: String): FileDoc? {
    val directory = asFile() ?: return find(name)
    val target = File(directory, name)
    check(target.canonicalFile == File(directory.canonicalFile, name)) { "无效的目标路径" }
    return if (target.exists()) FileDoc.fromFile(target) else null
}

private fun Book?.sameFileOwner(other: Book?): Boolean {
    if (this == null || other == null) return this == null && other == null
    return sameSourceBook(other) && originName == other.originName && latestChapterTime == other.latestChapterTime
}

internal suspend fun removeFolderFile(file: FileDoc): Boolean = folderWrites.withLock {
    val context = currentCoroutineContext()
    appDb.runInTransaction(Callable {
        file.requireUnchanged()
        check(file.owner() == null && !appDb.bookDao.hasFile(file.name)) { "文件已在书架中" }
        context.ensureActive()
        file.asFile()?.delete() ?: (file.asDocumentFile()?.delete() == true)
    })
}

private fun insertFileBook(book: Book) {
    val dao = appDb.bookDao
    // BookDao.insert uses REPLACE for both the URL and the unique (name, author) index.
    check(!dao.has(book.bookUrl) && !dao.has(book.name, book.author)) { "书架已存在《${book.name}》" }
    book.order = dao.minOrder - 1
    dao.insert(book)
}

internal suspend fun addFolderFile(file: FileDoc, storage: String?) = folderWrites.withLock {
    file.requireUnchanged()
    require(file.size > 0 && fileKind(file.name) != FileKind.UNKNOWN)
    if (ArchiveUtils.isArchive(file.name)) {
        importCopies(file, null, false, storage) { file.requireUnchanged() }
    } else {
        val context = currentCoroutineContext()
        if (file.owner() != null) return@withLock
        val draft = LocalBook.newFileBook(file)
        appDb.runInTransaction {
            context.ensureActive()
            file.requireUnchanged()
            if (file.owner() == null) insertFileBook(draft)
            context.ensureActive()
        }
    }
}

private fun safeImportName(name: String) {
    require(name.isNotBlank() && name == File(name).name && '\\' !in name &&
        fileKind(name) != FileKind.UNKNOWN) { "无效的导入文件名" }
}

internal suspend fun addDownloadedFile(
    file: RemoteBook,
    origin: String,
    replace: Boolean,
    checkServer: () -> Unit,
    download: suspend () -> InputStream
) {
    require(!file.isDir && origin.startsWith(BookType.webDavTag))
    safeImportName(file.filename)
    val storage = checkNotNull(AppConfig.defaultBookTreeUri) { "没有设置书籍保存位置" }
    val root = FileDoc.fromDir(storage)
    val before = root.lookup(file.filename)
    val owner = before?.owner()
    check(before == null || (replace && !before.isDir)) { "同名文件已存在" }
    val temp = File(appCtx.cacheDir, "download-${UUID.randomUUID()}")
    check(temp.mkdir())
    try {
        val staged = File(temp, file.filename)
        checkServer()
        val size = download().use { input -> staged.outputStream().use { input.copyTo(it) } }
        check(size > 0 && (file.size <= 0 || file.size == size)) { "下载文件不完整" }
        currentCoroutineContext().ensureActive()
        folderWrites.withLock {
            check(root.lookup(file.filename) == before && owner.sameFileOwner(before?.owner())) {
                "下载期间目标文件已变更"
            }
            importCopies(FileDoc.fromFile(staged), origin, replace, storage, checkServer)
        }
    } finally {
        temp.deleteRecursively()
    }
}

// A single archive is one shelf operation. On any failure, undo newly created files and
// restore the previous contents of files covered by an explicit re-import confirmation.
private suspend fun importCopies(
    source: FileDoc, remote: String?, replace: Boolean, storage: String?, validate: () -> Unit
) {
    val context = currentCoroutineContext()
    val root = FileDoc.fromDir(checkNotNull(storage) { "没有设置书籍保存位置" })
    val archive = ArchiveUtils.isArchive(source.name)
    val origin = remote ?: "${BookType.localTag}::${source.name}"
    val temp = File(appCtx.cacheDir, "import-${UUID.randomUUID()}")
    check(temp.mkdir())
    val targets = ImportTargets(root, temp)
    val refreshed = mutableListOf<Book>()
    fun verify() {
        context.ensureActive()
        check(storage == AppConfig.defaultBookTreeUri) { "书籍保存位置已变更" }
        validate()
    }
    try {
        verify()
        val entries = if (archive) {
            ArchiveUtils.deCompress(source, temp.path) { fileKind(it) == FileKind.BOOK }
        } else listOf(checkNotNull(source.asFile()))
        check(entries.isNotEmpty() && entries.distinctBy { it.name }.size == entries.size) { "压缩包为空或书籍文件名重复" }
        val drafts = entries.map { entry ->
            verify()
            val (target, previous) = targets.publish(entry, replace) { existing ->
                if (archive) check(existing?.isArchive == true && existing.archiveName == source.name) {
                    "同名文件不属于当前压缩包"
                }
            }
            val draft = previous ?: LocalBook.newFileBook(target)
            Triple(target, previous, draft)
        }
        if (archive && remote != null) targets.publish(checkNotNull(source.asFile()), replace) {
            check(it == null) { "压缩包地址已被书籍占用" }
        }
        appDb.runInTransaction {
            verify()
            for ((target, previous, draft) in drafts) {
                target.requireUnchanged()
                val current = target.owner()
                if (previous == null) {
                    check(current == null) { "目标书籍已存在" }
                    draft.origin = origin
                    if (archive) draft.addType(BookType.archive)
                    insertFileBook(draft)
                } else {
                    check(replace && current != null && previous.sameFileOwner(current)) { "书籍已变更，请刷新" }
                    current.origin = origin
                    if (archive) current.addType(BookType.archive) else current.removeType(BookType.archive)
                    current.latestChapterTime = -1
                    appDb.bookDao.update(current)
                    refreshed.add(current)
                }
            }
            verify()
        }
    } catch (error: Throwable) {
        targets.rollback(error)
        throw error
    } finally {
        if (!targets.keepBackup) temp.deleteRecursively()
    }
    refreshed.forEach { it.removeLocalUriCache() }
}

private class ImportTargets(private val root: FileDoc, private val temp: File) {
    private val undo = mutableListOf<() -> Unit>()
    var keepBackup = false
        private set

    private fun create(name: String, checkRollback: () -> Unit): FileDoc {
        val dir = root.asFile()
        if (dir != null) {
            val file = File(dir, name)
            check(file.createNewFile()) { "同名文件已存在" }
            undo.add {
                checkRollback()
                check(file.delete())
            }
            return FileDoc.fromFile(file)
        }
        val doc = root.asDocumentFile()?.createFile(FileUtils.getMimeType(name), name)
            ?: throw SecurityException("请重新设置书籍保存位置")
        undo.add {
            checkRollback()
            check(doc.delete())
        }
        return FileDoc.fromDocumentFile(doc).also { check(it.name == name) { "文件名已被占用" } }
    }

    fun publish(source: File, replace: Boolean, checkOwner: (Book?) -> Unit): Pair<FileDoc, Book?> {
        safeImportName(source.name)
        check(source.isFile && source.length() > 0) { "导入文件为空" }
        val existing = root.lookup(source.name)
        var written: FileDoc? = null
        var replacing = false
        val target = existing ?: create(source.name) { written?.requireUnchanged() }
        val owner = target.owner()
        if (existing != null || owner != null) {
            check(replace && !target.isDir) { "同名文件已存在" }
            checkOwner(owner)
        }
        if (existing != null) {
            val backup = File.createTempFile("previous-", ".bak", temp)
            existing.openInputStream().getOrThrow().use { input -> backup.outputStream().use { input.copyTo(it) } }
            existing.requireUnchanged()
            undo.add restore@{
                if (!replacing) return@restore
                written?.requireUnchanged()
                write(backup, existing)
                existing.asFile()?.setLastModified(existing.lastModified)
            }
        }
        write(source, target) {
            target.requireUnchanged()
            check(owner.sameFileOwner(target.owner())) { "目标书籍已变更" }
            replacing = true
        }
        val result = FileDoc.fromUri(target.uri, false)
        written = result
        check(result.size == source.length()) { "写入文件不完整" }
        return result to owner
    }

    private fun write(input: File, target: FileDoc, before: () -> Unit = {}) {
        val file = target.asFile()
        if (file == null) {
            before()
            checkNotNull(appCtx.contentResolver.openOutputStream(target.uri, "wt")).use { out ->
                input.inputStream().use { it.copyTo(out) }
            }
        } else if (input.length() == 0L) {
            before()
            file.outputStream().close()
        } else {
            input.inputStream().use { stream ->
                LocalBook.stageBookFile(stream, checkNotNull(file.parentFile)) { staged ->
                    before()
                    check(staged.renameTo(file)) { "无法替换本地书籍" }
                }
            }
        }
    }

    fun rollback(error: Throwable) {
        for (action in undo.asReversed()) runCatching(action).onFailure {
            error.addSuppressed(it)
            keepBackup = true
        }
    }
}
