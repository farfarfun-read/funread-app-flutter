package com.farfarfun.funread.api

import android.net.Uri
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.AppPattern.FileKind
import com.farfarfun.funread.constant.AppPattern.fileKind
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.exception.NoBooksDirException
import com.farfarfun.funread.help.book.archiveName
import com.farfarfun.funread.help.book.getExportFileName
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.book.usesLocalUri
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.analyzeRule.AnalyzeUrl
import com.farfarfun.funread.model.analyzeRule.CustomUrl
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.model.localBook.LocalBook
import com.farfarfun.funread.model.remote.RemoteBook
import com.farfarfun.funread.model.remote.RemoteBookWebDav
import com.farfarfun.funread.utils.ArchiveUtils
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.UrlUtil
import com.farfarfun.funread.utils.exists
import com.farfarfun.funread.utils.inputStream
import com.farfarfun.funread.utils.list
import com.farfarfun.funread.utils.openInputStream
import com.farfarfun.funread.utils.normalizeFileName
import java.io.File
import java.io.FileNotFoundException
import kotlin.coroutines.coroutineContext
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.ensureActive
import splitties.init.appCtx

internal class WebFile(val bookUrl: String, val url: String, val name: String) {
    val kind = fileKind(name)
    val suffix = UrlUtil.getSuffix(name)
}

internal suspend fun Book.downloadOptions(source: BookSource): List<WebFile> {
    val title = if (author.isBlank()) name else "$name 作者：$author"
    return downloadUrls.orEmpty().map { url ->
        coroutineContext.ensureActive()
        val request = AnalyzeUrl(url, source = source, coroutineContext = coroutineContext)
        WebFile(bookUrl, url, UrlUtil.getFileName(request) ?: "$title.${request.type}")
    }
}

internal suspend fun Book.saveDownload(
    file: WebFile, source: BookSource, checkRequest: () -> Unit = {}
): Pair<Uri, Book?> {
    require(file.bookUrl == bookUrl && source.bookSourceUrl == origin)
    checkRequest()
    val storage = AppConfig.defaultBookTreeUri?.takeIf { it.isNotBlank() } ?: throw NoBooksDirException()
    val name = getExportFileName(file.suffix).normalizeFileName()
    val online = copy()
    return storeBookStream(LocalBook.openDownload(file.url, source), name, storage,
        importBook = file.kind == FileKind.BOOK, online = online, context = coroutineContext) {
        checkRequest()
        check(sameSourceBook(online) && editedBookSource(online.origin)?.sameSearchSource(source) == true) {
            "书籍或书源已变更，请重新打开"
        }
    }
}

internal fun archiveBooks(file: FileDoc) =
    ArchiveUtils.getArchiveFilesName(file) { fileKind(it) == FileKind.BOOK }

internal fun archiveBooks(uri: Uri) = archiveBooks(FileDoc.fromUri(uri, false))

internal suspend fun shelfFile(name: String, local: FileDoc? = null): Book? {
    val dao = appDb.bookDao
    if (local != null) {
        require(!local.isDir && local.name == name)
        local.requireUnchanged()
        local.shelfOwner()?.let { return it }
    }
    val candidates = dao.localFileCandidates(name)
    check(candidates.size <= 1) { "有多本同名文件，请从书架打开原书" }
    val original = candidates.singleOrNull() ?: return null
    if (local == null) return original
    val previous = if (original.bookUrl.startsWith('/')) Uri.fromFile(File(original.bookUrl)) else Uri.parse(original.bookUrl)
    check(previous.inputStream(appCtx).getOrNull()?.use { true } != true) { "原书籍仍可读取，请勿替换为同名文件" }
    val saved = reloadLocalDirectory(original, original.copy(bookUrl = local.toString()))
    ReadBook.onChapterListUpdated(saved, previous = original)
    return saved
}

internal fun authorizedLocalBook(book: Book, folder: Uri): Book {
    require(book.isLocal && book.originName.isNotBlank())
    val matches = FileDoc.fromDir(folder).list { !it.isDir && it.name == book.originName }.orEmpty()
    val file = checkNotNull(matches.singleOrNull()) {
        if (matches.isEmpty()) "找不到文件 ${book.originName}" else "文件夹中有多个同名文件"
    }
    file.requireUnchanged()
    val owner = file.shelfOwner()
    check(owner == null || owner.sameSourceBook(book)) { "文件地址已被其他书籍使用" }
    file.openInputStream().getOrThrow().use { check(it.read() >= 0) { "书籍文件为空" } }
    return book.copy(bookUrl = if (book.usesLocalUri(file.uri)) book.bookUrl else file.toString())
}

private fun localFolder(path: String): FileDoc =
    if (path.startsWith('/')) FileDoc.fromFile(File(path)) else FileDoc.fromDir(path)

internal fun movedLocalFile(
    book: Book, roots: List<String> = listOfNotNull(AppConfig.defaultBookTreeUri, AppConfig.importBookPath)
): Uri? {
    require(book.isLocal)
    val visited = hashSetOf<String>()
    var selected: FileDoc? = null
    for (path in roots.distinct()) {
        if (path.isBlank()) continue
        val root = localFolder(path)
        if (!root.isDir || !root.exists()) continue
        val base = root.asFile()?.canonicalPath?.trimEnd('/')
        var remaining = 100
        fun scan(dir: FileDoc, depth: Int) {
            if (remaining <= 0) return
            val key = dir.asFile()?.canonicalPath ?: dir.uri.toString()
            if (!visited.add(key)) return
            remaining--
            val folders = mutableListOf<FileDoc>()
            for (item in dir.list().orEmpty()) {
                if (!item.isDir && item.name != book.originName) continue
                val local = item.asFile()
                if (local != null && base != null && !local.canonicalPath.startsWith("$base/")) continue
                if (item.isDir) {
                    if (depth > 0) folders.add(item)
                } else {
                    if (selected != null && selected?.uri != item.uri) {
                        throw FileNotFoundException("存在多个同名文件，请选择原书所在文件夹")
                    }
                    selected = item
                }
            }
            for (folder in folders) scan(folder, depth - 1)
        }
        scan(root, 5)
    }
    val candidate = selected ?: return null
    candidate.requireUnchanged()
    if (candidate.shelfOwner()?.sameSourceBook(book) == false) {
        throw FileNotFoundException("同名文件已属于其他书籍，请选择原书所在文件夹")
    }
    return candidate.uri
}

internal fun downloadedArchive(name: String): FileDoc? {
    val root = checkNotNull(AppConfig.defaultBookTreeUri) { "没有设置书籍保存位置" }
    val matches = localFolder(root).list { !it.isDir && it.name == name }.orEmpty()
    check(matches.size <= 1) { "存在多个同名压缩包" }
    return matches.singleOrNull()
}

internal fun importArchiveEntry(uri: Uri, entry: String, book: Book? = null): Book {
    return importArchiveEntry(FileDoc.fromUri(uri, false), entry, book)
}

internal fun shelfArchiveEntry(file: FileDoc, entry: String): Book? {
    file.requireUnchanged()
    val matches = appDb.bookDao.archiveFiles().filter { book ->
        book.isLocal && book.archiveName == file.name && (book.archiveEntry ?: book.originName) == entry
    }
    check(matches.size <= 1) { "有多本同名文件，请从书架打开原书" }
    return matches.singleOrNull()
}

internal fun importArchiveEntry(
    file: FileDoc, entry: String, book: Book? = null, context: CoroutineContext = EmptyCoroutineContext,
    validate: () -> Unit = {}
): Book {
    require(fileKind(entry) == FileKind.BOOK)
    val name = book?.getExportFileName(entry.substringAfterLast('.'))?.normalizeFileName() ?: File(entry).name
    return importBookArchive(file, saveAs = name, filter = { it == entry }, online = book,
        context = context, validate = validate).single()
}

internal suspend fun importLocalFiles(files: List<FileDoc>): Set<Uri> {
    val storage = AppConfig.defaultBookTreeUri
    return files.completedFiles { file ->
        addFolderFile(file, storage)
        true
    }
}

internal suspend fun deleteLocalFiles(files: List<FileDoc>) = files.completedFiles(::removeFolderFile)

private suspend fun List<FileDoc>.completedFiles(action: suspend (FileDoc) -> Boolean): Set<Uri> {
    val completed = mutableSetOf<Uri>()
    for (file in this) {
        coroutineContext.ensureActive()
        if (file.isDir || file.uri in completed) continue
        try {
            if (action(file)) completed.add(file.uri)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            AppLog.put("File ${file.name}\n${e.localizedMessage}", e)
        }
    }
    return completed
}

internal suspend fun RemoteBookWebDav.importRemoteFile(file: RemoteBook, replace: Boolean, checkServer: () -> Unit) {
    val source = BookType.webDavTag + CustomUrl(file.path).putAttribute("serverID", serverID).toString()
    addDownloadedFile(file, source, replace, checkServer) { openRemoteFile(file) }
}
