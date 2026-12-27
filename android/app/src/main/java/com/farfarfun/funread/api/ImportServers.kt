package com.farfarfun.funread.api

import android.net.Uri
import com.farfarfun.funread.constant.AppConst.DEFAULT_WEBDAV_ID
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.Server
import com.farfarfun.funread.help.AppWebDav
import com.farfarfun.funread.help.book.archiveName
import com.farfarfun.funread.help.book.isArchive
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.book.removeType
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.webdav.Authorization
import com.farfarfun.funread.lib.webdav.WebDav
import com.farfarfun.funread.model.analyzeRule.CustomUrl
import com.farfarfun.funread.model.remote.RemoteBook
import com.farfarfun.funread.model.remote.RemoteBookWebDav
import com.farfarfun.funread.utils.FileDoc
import java.io.File
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import org.json.JSONObject
import java.util.concurrent.Callable

internal fun importServer(id: Long, revision: Long): Server? = appDb.runInTransaction(Callable {
    if (revision == appDb.revision("servers")) appDb.serverDao.get(id) else null
})

private fun Server.matches(row: Server?) = row != null && id == row.id && name == row.name &&
    type == row.type && config == row.config && sortNumber == row.sortNumber

private fun Server.requireCurrent() {
    check(matches(appDb.serverDao.get(id))) { "服务器配置已变更，请重新打开" }
}

internal class ImportServerEdit(id: Long?) {
    private val original = id?.let { checkNotNull(appDb.serverDao.get(it)) { "服务器已删除" } }

    fun fields(): Map<String, String> {
        val config = original?.getConfigJsonObject()
        return listOf("url", "username", "password").associateWith { config?.optString(it).orEmpty() } +
            ("name" to original?.name.orEmpty())
    }

    fun save(name: String, url: String, username: String, password: String): Server {
        val config = original?.getConfigJsonObject() ?: JSONObject()
        config.put("url", url).put("username", username).put("password", password)
        return appDb.runInTransaction(Callable {
            original?.requireCurrent()
            val row = original?.copy() ?: Server().also {
                while (appDb.serverDao.get(it.id) != null) it.id++
            }
            row.name = name
            row.config = config.toString()
            if (original == null) appDb.serverDao.insert(row) else appDb.serverDao.update(row)
            row
        })
    }
}

internal fun removeImportServer(server: Server) {
    appDb.runInTransaction {
        server.requireCurrent()
        appDb.serverDao.delete(server)
        if (AppConfig.remoteServerId == server.id) AppConfig.remoteServerId = DEFAULT_WEBDAV_ID
    }
}

internal fun chooseImportServer(server: Server?) {
    appDb.runInTransaction {
        server?.requireCurrent()
        AppConfig.remoteServerId = server?.id ?: DEFAULT_WEBDAV_ID
    }
}

// Never send a server's credentials to a different authority or reuse a directory from its previous root.
internal fun inImportRoot(root: String, path: String): Boolean {
    fun parse(value: String) = CustomUrl(value).getUrl()
        .replaceFirst(Regex("^davs://"), "https://").replaceFirst(Regex("^dav://"), "http://")
        .toHttpUrlOrNull()
    val base = parse(root) ?: return false
    val target = parse(path) ?: return false
    val prefix = base.pathSegments.dropLastWhile { it.isEmpty() }
    return base.scheme == target.scheme && base.host == target.host && base.port == target.port &&
        target.username == base.username && target.password == base.password &&
        target.pathSegments.take(prefix.size) == prefix &&
        target.pathSegments.none { '/' in it || '\\' in it || it == "." || it == ".." }
}

// Persisted origins belong to the importing server, independently of the currently open picker.
internal class StoredBookRemote(url: String) {
    private val location = CustomUrl(url)
    private val serverId = location.getAttr()["serverID"]?.let {
        it.toString().toBigDecimal().longValueExact()
    } ?: DEFAULT_WEBDAV_ID
    private val server = if (serverId == DEFAULT_WEBDAV_ID) null
        else checkNotNull(appDb.serverDao.get(serverId)) { "原服务器已删除" }
    private val fallback = if (server == null) checkNotNull(AppWebDav.defaultBookWebDav) { "未配置 WebDAV" } else null
    private val resource: WebDav

    init {
        val config = server?.getWebDavConfig()
        val root = checkNotNull(config?.url ?: fallback?.rootBookUrl) { "服务器配置无效" }
        require(inImportRoot(root, location.getUrl())) { "书籍地址不在原服务器目录内" }
        resource = WebDav(location.getUrl(), if (config == null) checkNotNull(fallback).authorization else Authorization(config))
    }

    internal fun requireCurrent() {
        if (server == null) check(AppWebDav.defaultBookWebDav === fallback) { "默认服务器已变更" }
        else server.requireCurrent()
    }

    suspend fun details(): RemoteBook? {
        requireCurrent()
        val result = resource.getWebDavFile()
        currentCoroutineContext().ensureActive()
        requireCurrent()
        return result?.let { RemoteBook(it) }
    }

    suspend fun restore(book: Book, expectedSize: Long = 0L): Uri {
        val storage = checkNotNull(AppConfig.defaultBookTreeUri) { "没有设置书籍保存位置" }
        val name = if (book.isArchive) book.archiveName else book.originName
        requireCurrent()
        return storeBookStream(resource.downloadInputStream(), name, storage, owner = book,
            context = currentCoroutineContext(), expectedSize = expectedSize, validate = ::requireCurrent).first
    }
}

internal fun remoteBookDestination(root: String, name: String): String {
    safeImportName(name)
    val location = root.trimEnd('/') + "/" + Uri.encode(name)
    require(inImportRoot(root, location)) { "不能上传到服务器目录外" }
    return location
}

internal suspend fun saveBookUpload(
    original: Book, remote: String, validate: () -> Unit, upload: suspend (FileDoc) -> Unit
): Book {
    require(original.isLocal)
    val context = currentCoroutineContext()
    val file = if (original.bookUrl.startsWith('/')) FileDoc.fromFile(File(original.bookUrl))
        else FileDoc.fromUri(Uri.parse(original.bookUrl), false)
    fun current(): Book {
        context.ensureActive()
        validate()
        file.requireUnchanged()
        check(file.size > 0 && file.name == original.originName &&
            file.shelfOwner()?.sameSourceBook(original) == true) { "书籍文件已变更" }
        return currentToc(original)
    }
    current()
    upload(file)
    return appDb.runInTransaction(Callable {
        val book = current()
        book.origin = BookType.webDavTag + remote
        book.lastCheckTime = System.currentTimeMillis()
        // Upload sends the extracted file. A later recovery must not try to unpack it.
        if (book.isArchive) {
            book.removeType(BookType.archive)
            book.recordArchiveEntry(null)
        }
        appDb.bookDao.update(book)
        context.ensureActive()
        book
    })
}

internal suspend fun RemoteBookWebDav.uploadLocalBook(book: Book, validate: () -> Unit): Book {
    val destination = remoteBookDestination(rootBookUrl, book.originName)
    val saved = CustomUrl(destination).putAttribute("serverID", serverID).toString()
    return saveBookUpload(book, saved, validate) { file ->
        val dav = WebDav(destination, authorization)
        val path = file.asFile()
        if (path != null) dav.upload(path) else dav.upload(file.uri)
    }
}

internal fun Book.acceptUpload(saved: Book) {
    origin = saved.origin
    lastCheckTime = saved.lastCheckTime
    if (isArchive) {
        removeType(BookType.archive)
        recordArchiveEntry(null)
    }
}

internal class ImportServer private constructor(
    private val id: Long, private val saved: Server?, private val client: RemoteBookWebDav
) {
    val isDefault get() = saved == null

    fun sameRoot(other: ImportServer?) = other != null && id == other.id &&
        client.rootBookUrl == other.client.rootBookUrl && client.authorization == other.client.authorization

    private fun requireCurrent() {
        check(id == AppConfig.remoteServerId) { "服务器已切换，请刷新" }
        if (saved != null) saved.requireCurrent()
        else check(AppWebDav.defaultBookWebDav === client && appDb.serverDao.get(id) == null) {
            "默认服务器已变更，请刷新"
        }
    }

    suspend fun files(path: String?): List<RemoteBook> {
        requireCurrent()
        val root = client.rootBookUrl
        require(path == null || inImportRoot(root, path)) { "远程文件夹已变更" }
        val rows = client.getRemoteBookList(path ?: root)
        val shelf = importShelfNames()
        currentCoroutineContext().ensureActive()
        requireCurrent()
        return rows.filter { inImportRoot(root, it.path) }.distinctBy { it.path }.onEach {
            it.isOnBookShelf = !it.isDir && it.filename in shelf
        }
    }

    suspend fun addFile(file: RemoteBook, replace: Boolean, storage: String?) {
        require(inImportRoot(client.rootBookUrl, file.path)) { "远程文件已变更" }
        client.importRemoteFile(file, replace) {
            check(AppConfig.defaultBookTreeUri == storage) { "书籍保存位置已变更" }
            requireCurrent()
        }
    }

    companion object {
        suspend fun open(): ImportServer {
            val id = AppConfig.remoteServerId
            val saved = appDb.serverDao.get(id)
            val client = if (saved != null) {
                val config = checkNotNull(saved.getWebDavConfig()) { "服务器配置无效" }
                RemoteBookWebDav(config.url, Authorization(config), id)
            } else {
                checkNotNull(AppWebDav.defaultBookWebDav) { "webDav没有配置" }
            }
            currentCoroutineContext().ensureActive()
            return ImportServer(id, saved, client).also { it.requireCurrent() }
        }
    }
}
