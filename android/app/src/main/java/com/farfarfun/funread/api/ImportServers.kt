package com.farfarfun.funread.api

import com.farfarfun.funread.constant.AppConst.DEFAULT_WEBDAV_ID
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Server
import com.farfarfun.funread.help.AppWebDav
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.webdav.Authorization
import com.farfarfun.funread.model.analyzeRule.CustomUrl
import com.farfarfun.funread.model.remote.RemoteBook
import com.farfarfun.funread.model.remote.RemoteBookWebDav
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import org.json.JSONObject
import java.util.concurrent.Callable

internal fun importServers() = appDb.serverDao.observeAll()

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
