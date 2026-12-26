package com.farfarfun.funread.api

import com.farfarfun.funread.appCtx
import android.net.Uri
import com.farfarfun.funread.constant.AppPattern.FileKind
import com.farfarfun.funread.constant.AppPattern.fileKind
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.exception.EmptyFileException
import com.farfarfun.funread.exception.NoBooksDirException
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.addType
import com.farfarfun.funread.help.book.archiveName
import com.farfarfun.funread.help.book.isArchive
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.book.removeLocalUriCache
import com.farfarfun.funread.help.book.removeType
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.localBook.LocalBook
import com.farfarfun.funread.model.remote.RemoteBook
import com.farfarfun.funread.utils.ArchiveUtils
import com.farfarfun.funread.utils.createDocument
import com.farfarfun.funread.utils.deleteDocument
import com.farfarfun.funread.utils.createFolderIfNotExist
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.FileUtils
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.list
import com.farfarfun.funread.utils.openInputStream
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext
import java.io.File
import java.io.FileNotFoundException
import java.io.InputStream
import java.util.UUID
import java.util.concurrent.Callable

// A second picker can be open while a batch is importing or deleting files.
private val folderWrites = Any()

internal fun FileDoc.requireUnchanged() {
    val regular = asFile()?.isFile ?: appCtx.contentResolver.getType(uri).let {
        !it.isNullOrEmpty() && it != android.provider.DocumentsContract.Document.MIME_TYPE_DIR
    }
    check(!isDir && regular &&
        this == FileDoc.fromUri(uri, false)) { "文件已变更，请刷新 $name" }
}

internal fun FileDoc.shelfOwner(): Book? {
    val direct = editedBook(toString())
    val alias = if (uri.scheme == "file") editedBook(uri.toString()) else null
    check(direct == null || alias == null) { "文件地址已被其他书籍使用" }
    val row = direct ?: alias
    if (row != null) check(row.isLocal && row.originName == name) { "文件地址已被其他书籍使用" }
    return row
}

private fun FileDoc.lookup(name: String): FileDoc? {
    val directory = asFile() ?: return list { it.name == name }.orEmpty().also {
        check(it.size <= 1) { "文件夹中有多个同名文件" }
    }.singleOrNull()
    val target = File(directory, name)
    check(target.canonicalFile == File(directory.canonicalFile, name)) { "无效的目标路径" }
    return if (target.exists()) FileDoc.fromFile(target) else null
}

private fun Book?.sameFileOwner(other: Book?): Boolean {
    if (this == null || other == null) return this == null && other == null
    return sameSourceBook(other) && originName == other.originName && latestChapterTime == other.latestChapterTime &&
        isArchive == other.isArchive && archiveEntry == other.archiveEntry
}

// Local books keep the exact member path even when the download is given a different file name.
private const val ARCHIVE_ENTRY = "funread.archiveEntry"
internal val Book.archiveEntry get() = if (isArchive) variableMap[ARCHIVE_ENTRY] else null

internal fun Book.recordArchiveEntry(entry: String?) {
    if (entry == null) {
        if (variableMap.remove(ARCHIVE_ENTRY) == null) return
    } else variableMap[ARCHIVE_ENTRY] = entry
    variable = GSON.toJson(variableMap)
}

internal suspend fun removeFolderFile(file: FileDoc): Boolean {
    val context = currentCoroutineContext()
    return synchronized(folderWrites) {
        appDb.runInTransaction(Callable {
            file.requireUnchanged()
            check(file.shelfOwner() == null && !appDb.bookDao.hasFile(file.name)) { "文件已在书架中" }
            context.ensureActive()
            file.asFile()?.delete() ?: file.uri.deleteDocument()
        })
    }
}

internal fun removeLocalBookFiles(book: Book, original: Boolean): Unit = synchronized(folderWrites) {
    // A concurrent reimport now owns the cache and the source. Never recurse into an unexpected directory.
    if (!book.isLocal || editedBook(book.bookUrl) != null) return@synchronized
    book.removeLocalUriCache()
    BookHelp.clearCache(book)
    val cover = LocalBook.getCoverPath(book)
    if (book.coverUrl == cover) File(cover).delete()
    if (!original) return@synchronized
    val file = if (book.bookUrl.startsWith('/')) FileDoc.fromFile(File(book.bookUrl))
        else FileDoc.fromUri(Uri.parse(book.bookUrl), false)
    if (file.name != book.originName || file.isDir || file.shelfOwner() != null) return@synchronized
    file.requireUnchanged()
    if (!(file.asFile()?.delete() ?: file.uri.deleteDocument())) error("无法删除书籍原文件")
}

private fun insertFileBook(book: Book) {
    val dao = appDb.bookDao
    // BookDao.insert uses REPLACE for both the URL and the unique (name, author) index.
    check(!dao.has(book.bookUrl) && !dao.has(book.name, book.author)) { "书架已存在《${book.name}》" }
    book.order = dao.minOrder - 1
    dao.insert(book)
}

internal suspend fun addFolderFile(file: FileDoc, storage: String?) {
    val context = currentCoroutineContext()
    if (ArchiveUtils.isArchive(file.name)) {
        importBookArchive(file, storage, context = context)
    } else {
        importSingleBook(file, context)
    }
}

internal fun importSingleBook(
    file: FileDoc, context: CoroutineContext = EmptyCoroutineContext, validate: () -> Unit = {}
): Book =
    synchronized(folderWrites) {
        context.ensureActive()
        validate()
        file.requireUnchanged()
        if (file.size == 0L) throw EmptyFileException("Unexpected empty File")
        require(fileKind(file.name) == FileKind.BOOK) { "不支持的书籍文件" }
        // Opening the same file again must retain user-edited chapters and reader progress.
        file.shelfOwner()?.let { return@synchronized it }
        val draft = LocalBook.newFileBook(file)
        appDb.runInTransaction(Callable {
            context.ensureActive()
            validate()
            file.requireUnchanged()
            val book = file.shelfOwner() ?: draft.also(::insertFileBook)
            validate()
            context.ensureActive()
            book
        })
    }

internal fun importBookArchive(
    file: FileDoc, storage: String? = AppConfig.defaultBookTreeUri,
    saveAs: String? = null, filter: ((String) -> Boolean)? = null,
    online: Book? = null, context: CoroutineContext = EmptyCoroutineContext,
    validate: () -> Unit = {}
): List<Book> = synchronized(folderWrites) {
    require(ArchiveUtils.isArchive(file.name))
    importCopies(file, null, false, storage, context, saveAs, filter, online) {
        file.requireUnchanged()
        validate()
    }
}

internal fun safeImportName(name: String) {
    require(NativeCore.importName(name.toCharArray())) { "无效的导入文件名" }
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
    require(fileKind(file.filename) != FileKind.UNKNOWN)
    val storage = checkNotNull(AppConfig.defaultBookTreeUri) { "没有设置书籍保存位置" }
    val root = FileDoc.fromDir(storage)
    val before = root.lookup(file.filename)
    val owner = before?.shelfOwner()
    check(before == null || (replace && !before.isDir)) { "同名文件已存在" }
    val temp = File(appCtx.cacheDir, "download-${UUID.randomUUID()}")
    check(temp.mkdir())
    try {
        val staged = File(temp, file.filename)
        checkServer()
        val size = download().use { input -> staged.outputStream().use { input.copyTo(it) } }
        check(size > 0 && (file.size <= 0 || file.size == size)) { "下载文件不完整" }
        val context = currentCoroutineContext()
        context.ensureActive()
        synchronized(folderWrites) {
            check(root.lookup(file.filename) == before && owner.sameFileOwner(before?.shelfOwner())) {
                "下载期间目标文件已变更"
            }
            importCopies(FileDoc.fromFile(staged), origin, replace, storage, context, validate = checkServer)
        }
    } finally {
        temp.deleteRecursively()
    }
}

// A single archive is one shelf operation. On any failure, undo newly created files and
// restore the previous contents of files covered by an explicit re-import confirmation.
private fun importCopies(
    source: FileDoc, remote: String?, replace: Boolean, storage: String?, context: CoroutineContext,
    saveAs: String? = null, filter: ((String) -> Boolean)? = null, online: Book? = null,
    validate: () -> Unit
): List<Book> {
    val archive = ArchiveUtils.isArchive(source.name)
    val origin = remote ?: "${BookType.localTag}::${source.name}"
    val saved = mutableListOf<Book>()
    fun verify() {
        context.ensureActive()
        check(storage == AppConfig.defaultBookTreeUri) { "书籍保存位置已变更" }
        validate()
        context.ensureActive()
    }
    withImportTargets(storage) { targets, temp ->
        verify()
        val paths = mutableListOf<String>()
        val entries = if (archive) {
            ArchiveUtils.deCompress(source, temp, { context.ensureActive() }) {
                fileKind(it) == FileKind.BOOK && filter?.invoke(it) != false && paths.add(it)
            }
        } else listOf(checkNotNull(source.asFile()))
        check(entries.isNotEmpty() && entries.distinctBy { it.name }.size == entries.size) { "压缩包为空或书籍文件名重复" }
        require(saveAs == null || entries.size == 1) { "多本书籍不能使用同一文件名" }
        val drafts = entries.map { entry ->
            verify()
            val name = saveAs ?: entry.name
            require(fileKind(name) == FileKind.BOOK) { "不支持的书籍文件" }
            val (target, previous) = targets.publish(entry, replace, name) { existing ->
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
            for ((index, item) in drafts.withIndex()) {
                val (target, previous, draft) = item
                target.requireUnchanged()
                val current = target.shelfOwner()
                if (previous == null) {
                    check(current == null) { "目标书籍已存在" }
                    draft.origin = origin
                    if (archive) draft.addType(BookType.archive)
                    if (archive) draft.recordArchiveEntry(paths[index])
                    draft.applyOnlineDetails(online)
                    insertFileBook(draft)
                    saved.add(draft)
                } else {
                    check(replace && current != null && previous.sameFileOwner(current)) { "书籍已变更，请刷新" }
                    current.origin = origin
                    if (archive) current.addType(BookType.archive) else current.removeType(BookType.archive)
                    current.recordArchiveEntry(paths.getOrNull(index))
                    current.latestChapterTime = -1
                    appDb.bookDao.update(current)
                    saved.add(current)
                }
            }
            verify()
        }
    }
    saved.forEach { it.removeLocalUriCache() }
    return saved
}

private fun Book.applyOnlineDetails(online: Book?) {
    if (online == null) return
    name = online.name.ifBlank { name }
    author = online.author.ifBlank { author }
    coverUrl = online.coverUrl
    if (!online.intro.isNullOrBlank()) intro = online.intro
}

internal fun isShelfFile(fileName: String): Boolean = appDb.bookDao.hasFile(fileName)

internal fun mergeLocalDetails(local: Book, online: Book?): Book {
    online ?: return local
    return appDb.runInTransaction(Callable {
        val current = checkNotNull(editedBook(local.bookUrl)) { "书籍已删除" }
        check(current.isLocal && current.sameFileOwner(local)) { "书籍已变更" }
        current.applyOnlineDetails(online)
        appDb.bookDao.update(current)
        current
    })
}

private fun extractMember(book: Book, source: FileDoc, temp: File): File {
    val entry = book.archiveEntry ?: run {
        val matches = ArchiveUtils.getArchiveFilesName(source) { File(it).name == book.originName }
        matches.firstOrNull { it == book.originName } ?: matches.singleOrNull()
            ?: throw FileNotFoundException("无法确定压缩包中的原书籍 ${book.originName}")
    }
    return ArchiveUtils.deCompress(source, temp) { it == entry }.single()
}

internal fun restoreArchivedFile(book: Book, uri: Uri): Uri {
    val storage = AppConfig.defaultBookTreeUri
    val archive = FileDoc.fromUri(uri, false)
    val temp = File(appCtx.cacheDir, "restore-${UUID.randomUUID()}")
    check(temp.mkdir()) { "无法创建解压目录" }
    return try {
        val file = extractMember(book, archive, temp)
        storeBookStream(file.inputStream(), book.originName, storage, owner = book) { archive.requireUnchanged() }.first
    } finally {
        temp.deleteRecursively()
    }
}

// Consume a possibly remote stream before taking the local write lock. The file and its
// shelf row share a rollback scope, including failures while parsing local metadata.
internal fun storeBookStream(
    input: InputStream, name: String, storage: String? = AppConfig.defaultBookTreeUri,
    owner: Book? = null, importBook: Boolean = false, online: Book? = null,
    context: CoroutineContext = EmptyCoroutineContext, expectedSize: Long = 0L, validate: () -> Unit = {}
): Pair<Uri, Book?> {
    fun verify() {
        context.ensureActive()
        check(storage == AppConfig.defaultBookTreeUri) { "书籍保存位置已变更" }
        validate()
        context.ensureActive()
    }
    var pending: File? = null
    try {
        val staged = input.use { source ->
            if (storage.isNullOrBlank()) throw NoBooksDirException()
            safeImportName(name)
            require(!importBook || owner == null && fileKind(name) == FileKind.BOOK)
            verify()
            val suffix = if (owner?.isArchive == true && name == owner.archiveName) ".${name.substringAfterLast('.')}" else ".tmp"
            val file = File.createTempFile("book-", suffix, appCtx.cacheDir)
            pending = file
            file.outputStream().use { output ->
                val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
                while (true) {
                    context.ensureActive()
                    val count = source.read(buffer)
                    if (count < 0) break
                    output.write(buffer, 0, count)
                }
            }
            check(file.length() > 0L) { "下载书籍为空" }
            check(expectedSize <= 0L || file.length() == expectedSize) { "下载书籍不完整" }
            file
        }
        return synchronized(folderWrites) {
            verify()
            withImportTargets(storage) { targets, temp ->
                if (owner != null) check(owner.sameFileOwner(editedBook(owner.bookUrl))) { "原书籍已变更" }
                if (owner == null && (!importBook || online == null)) {
                    targets.identical(staged, name, context, allowShelf = importBook)?.let {
                        verify()
                        val book = if (importBook) importSingleBook(it, context, ::verify) else null
                        return@withImportTargets it.uri to book
                    }
                }
                // Validate the selected member before publishing either half of a remote archive.
                val archive = owner?.takeIf { it.isArchive && it.archiveName == name }
                val content = if (archive != null) extractMember(archive, FileDoc.fromFile(staged), temp) else staged
                verify()
                val zip = if (archive != null) targets.publish(staged, replace = true, name = name) {
                    check(it == null && appDb.bookDao.archiveFiles().none { row ->
                        row.archiveName == name && row.origin != archive.origin
                    }) { "同名压缩包已被其他书籍使用" }
                }.first else null
                val (target, previous) = targets.publish(content, owner != null, archive?.originName ?: name) { existing ->
                    check(owner != null && owner.sameFileOwner(existing)) {
                        "同名文件不属于当前书籍"
                    }
                }
                owner?.checkLocalTarget(target.uri)
                val draft = if (importBook) LocalBook.newFileBook(target).apply { applyOnlineDetails(online) } else null
                appDb.runInTransaction {
                    verify()
                    if (owner != null) check(owner.sameFileOwner(editedBook(owner.bookUrl))) { "原书籍已变更" }
                    zip?.requireUnchanged()
                    target.requireUnchanged()
                    check(previous.sameFileOwner(target.shelfOwner())) { "目标书籍已变更" }
                    if (draft != null) insertFileBook(draft)
                    verify()
                }
                target.uri to draft
            }
        }
    } finally {
        pending?.delete()
    }
}

internal fun publishExports(
    path: String, files: List<File>, context: CoroutineContext,
    pictures: Map<File, List<String>> = emptyMap(), verify: () -> Unit
): List<FileDoc> = synchronized(folderWrites) {
    require(files.isNotEmpty() && files.distinctBy { it.name }.size == files.size) { "导出文件为空或文件名重复" }
    files.forEach { safeImportName(it.name) }
    withImportTargets(path) { targets, _ ->
        val published = (pictures.keys.toList() + files).map { file ->
            context.ensureActive()
            verify()
            context.ensureActive()
            targets.publish(file, replace = true, folders = pictures[file].orEmpty()) { owner ->
                check(owner == null) { "不能覆盖书架中的书籍" }
            }.first
        }
        check(published.map { it.uri }.distinct().size == published.size) { "导出文件重名" }
        context.ensureActive()
        verify()
        published.forEach { file ->
            file.requireUnchanged()
            check(file.shelfOwner() == null) { "导出文件已被书籍占用" }
        }
        context.ensureActive()
        published.takeLast(files.size)
    }
}

private inline fun <T> withImportTargets(storage: String?, action: (ImportTargets, File) -> T): T {
    if (storage.isNullOrBlank()) throw NoBooksDirException()
    val root = if (storage.startsWith('/')) FileDoc.fromFile(File(storage)) else FileDoc.fromDir(storage)
    check(root.isDir) { "请重新设置保存位置" }
    val temp = File(appCtx.cacheDir, "import-${UUID.randomUUID()}")
    check(temp.mkdir())
    val targets = ImportTargets(root, temp)
    try {
        return action(targets, temp)
    } catch (error: Throwable) {
        targets.rollback(error)
        throw error
    } finally {
        if (!targets.keepBackup) temp.deleteRecursively()
    }
}

private class ImportTargets(private val root: FileDoc, private val temp: File) {
    private val undo = mutableListOf<() -> Unit>()
    var keepBackup = false
        private set

    // Reopening a shared book or a canceled archive picker must not overwrite the previous copy.
    fun identical(source: File, name: String, context: CoroutineContext, allowShelf: Boolean): FileDoc? {
        val file = root.lookup(name) ?: return null
        if (file.isDir || file.size != source.length() || (!allowShelf && file.shelfOwner() != null)) return null
        file.openInputStream().getOrThrow().use { existing ->
            source.inputStream().buffered().use { expected ->
                val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
                val sample = java.io.DataInputStream(expected)
                val copy = ByteArray(buffer.size)
                while (true) {
                    context.ensureActive()
                    val count = existing.read(buffer)
                    if (count < 0) break
                    sample.readFully(copy, 0, count)
                    if ((0 until count).any { buffer[it] != copy[it] }) return null
                }
                if (sample.read() != -1) return null
            }
        }
        file.requireUnchanged()
        return file
    }

    private fun FileDoc.create(name: String, checkRollback: () -> Unit): FileDoc {
        val dir = asFile()
        if (dir != null) {
            val file = File(dir, name)
            check(file.createNewFile()) { "同名文件已存在" }
            undo.add {
                checkRollback()
                check(file.delete())
            }
            return FileDoc.fromFile(file)
        }
        val doc = createDocument(name, FileUtils.getMimeType(name))
        undo.add {
            checkRollback()
            check(doc.deleteDocument())
        }
        return FileDoc.fromUri(doc, false).also { check(!it.isDir && it.name == name) { "文件名已被占用" } }
    }

    fun publish(
        source: File, replace: Boolean, name: String = source.name,
        folders: List<String> = emptyList(), checkOwner: (Book?) -> Unit
    ): Pair<FileDoc, Book?> {
        safeImportName(name)
        check(source.isFile && source.length() > 0) { "导入文件为空" }
        val destination = folders.fold(root) { parent, folder ->
            safeImportName(folder)
            // lookup rejects symlinks before creating a child directory.
            val next = parent.lookup(folder) ?: parent.createFolderIfNotExist(folder)
            check(next.isDir && next.name == folder) { "无效的导出目录" }
            next
        }
        val existing = destination.lookup(name)
        var written: FileDoc? = null
        var replacing = false
        val target = existing ?: destination.create(name) { written?.requireUnchanged() }
        val owner = target.shelfOwner()
        if (existing != null || owner != null) {
            check(replace && !target.isDir) { "同名文件已存在" }
            checkOwner(owner)
        }
        if (existing != null) {
            val backup = File.createTempFile("previous-", ".bak", temp)
            existing.openInputStream().getOrThrow().use { input -> backup.outputStream().use { input.copyTo(it) } }
            check(existing.size <= 0 || backup.length() == existing.size) { "备份原书籍不完整" }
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
            check(owner.sameFileOwner(target.shelfOwner())) { "目标书籍已变更" }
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
