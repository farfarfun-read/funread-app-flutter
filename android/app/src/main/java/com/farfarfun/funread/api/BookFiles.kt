package com.farfarfun.funread.api

import android.net.Uri
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.AppPattern.FileKind
import com.farfarfun.funread.constant.AppPattern.fileKind
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.book.getExportFileName
import com.farfarfun.funread.help.book.isLocal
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
import com.farfarfun.funread.utils.find
import kotlin.coroutines.coroutineContext
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.runBlocking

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

internal suspend fun Book.saveDownload(file: WebFile, source: BookSource): Pair<Uri, Book?> {
    require(file.bookUrl == bookUrl && source.bookSourceUrl == origin)
    val uri = LocalBook.saveBookFile(file.url, getExportFileName(file.suffix), source)
    coroutineContext.ensureActive()
    return uri to if (file.kind == FileKind.BOOK) LocalBook.importFile(uri) else null
}

internal fun archiveBooks(file: FileDoc) =
    ArchiveUtils.getArchiveFilesName(file) { fileKind(it) == FileKind.BOOK }

internal fun archiveBooks(uri: Uri) = archiveBooks(FileDoc.fromUri(uri, false))

internal fun shelfFile(name: String, local: FileDoc? = null): Book? {
    val dao = appDb.bookDao
    if (local != null) {
        require(!local.isDir && local.name == name)
        val current = dao.getBook(local.toString())
        if (current != null) {
            check(current.isLocal && current.originName == name) { "文件地址已被其他书籍使用" }
            return current
        }
    }
    val original = dao.getBookByFileName(name)?.takeIf { it.isLocal } ?: return null
    if (local == null) return original
    val saved = runBlocking { reloadLocalDirectory(original, original.copy(bookUrl = local.toString())) }
    ReadBook.onChapterListUpdated(saved, previous = original)
    return saved
}

internal fun downloadedArchive(name: String): FileDoc? {
    val root = checkNotNull(AppConfig.defaultBookTreeUri) { "没有设置书籍保存位置" }
    return FileDoc.fromUri(Uri.parse(root), true).find(name)?.takeUnless { it.isDir }
}

internal fun importArchiveEntry(uri: Uri, entry: String, book: Book? = null): Book {
    require(fileKind(entry) == FileKind.BOOK)
    val name = book?.getExportFileName(entry.substringAfterLast('.')) ?: entry
    return LocalBook.importArchiveFile(uri, name) { it == entry }.first()
}

internal suspend fun importLocalFiles(files: List<FileDoc>) = files.completedFiles { file ->
    LocalBook.importFiles(file.uri)
    true
}

internal suspend fun deleteLocalFiles(files: List<FileDoc>) = files.completedFiles { file ->
    val local = file.asFile()
    if (local != null) local.isFile && local.delete()
    else file.asDocumentFile()?.let { it.isFile && it.delete() } == true
}

private suspend fun List<FileDoc>.completedFiles(action: (FileDoc) -> Boolean): Set<Uri> {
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

internal suspend fun RemoteBookWebDav.importRemoteFile(file: RemoteBook) {
    require(!file.isDir)
    val uri = downloadRemoteBook(file)
    coroutineContext.ensureActive()
    val source = BookType.webDavTag + CustomUrl(file.path).putAttribute("serverID", serverID).toString()
    LocalBook.importFiles(uri).forEach { book ->
        book.origin = source
        book.save()
    }
}
