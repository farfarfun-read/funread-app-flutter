package com.farfarfun.funread.help

import android.net.Uri
import com.farfarfun.funread.R
import com.farfarfun.funread.api.ProgressAction
import com.farfarfun.funread.api.ProgressMode
import com.farfarfun.funread.api.actionFor
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookProgress
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.storage.Backup
import com.farfarfun.funread.help.storage.Restore
import com.farfarfun.funread.lib.webdav.Authorization
import com.farfarfun.funread.lib.webdav.WebDav
import com.farfarfun.funread.lib.webdav.WebDavException
import com.farfarfun.funread.lib.webdav.WebDavFile
import com.farfarfun.funread.model.remote.RemoteBookWebDav
import com.farfarfun.funread.utils.fileOrder
import com.farfarfun.funread.utils.FileUtils
import com.farfarfun.funread.utils.NetworkUtils
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.UrlUtil
import com.farfarfun.funread.utils.compress.ZipUtils
import com.farfarfun.funread.utils.getPrefString
import com.farfarfun.funread.utils.isJson
import com.farfarfun.funread.utils.normalizeFileName
import com.farfarfun.funread.utils.removePref
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.runBlocking
import splitties.init.appCtx
import java.io.File

/**
 * webDav初始化会访问网络,不要放到主线程
 */
object AppWebDav {
    private const val defaultWebDavUrl = "https://dav.jianguoyun.com/dav/"
    private val bookProgressUrl get() = "${rootWebDavUrl}bookProgress/"
    private val exportsWebDavUrl get() = "${rootWebDavUrl}books/"
    private val bgWebDavUrl get() = "${rootWebDavUrl}background/"

    var authorization: Authorization? = null
        private set

    var defaultBookWebDav: RemoteBookWebDav? = null

    val isOk get() = authorization != null

    val isJianGuoYun get() = rootWebDavUrl.startsWith(defaultWebDavUrl, true)

    init {
        runBlocking {
            upConfig()
        }
    }

    private val rootWebDavUrl: String
        get() {
            val configured = appCtx.getPrefString(PreferKey.webDavUrl).orEmpty()
            val directory = AppConfig.webDavDir.orEmpty()
            if (NativeCore.available) {
                NativeCore.webDavRoot(configured.toCharArray(), directory.toCharArray())
                    ?.let { return it.concatToString() }
            }
            var url = configured.trim().ifEmpty { defaultWebDavUrl }
            if (!url.endsWith("/")) url += "/"
            val dir = directory.trim()
            if (dir.isNotEmpty()) url += "$dir/"
            return url
        }

    suspend fun upConfig() {
        kotlin.runCatching {
            authorization = null
            defaultBookWebDav = null
            val account = appCtx.getPrefString(PreferKey.webDavAccount)
            val password = appCtx.getPrefString(PreferKey.webDavPassword)
            if (!account.isNullOrEmpty() && !password.isNullOrEmpty()) {
                val mAuthorization = Authorization(account, password)
                checkAuthorization(mAuthorization)
                WebDav(rootWebDavUrl, mAuthorization).makeAsDir()
                WebDav(bookProgressUrl, mAuthorization).makeAsDir()
                WebDav(exportsWebDavUrl, mAuthorization).makeAsDir()
                WebDav(bgWebDavUrl, mAuthorization).makeAsDir()
                defaultBookWebDav = RemoteBookWebDav(exportsWebDavUrl, mAuthorization)
                authorization = mAuthorization
            }
        }
    }

    @Throws(WebDavException::class)
    private suspend fun checkAuthorization(authorization: Authorization) {
        if (!WebDav(rootWebDavUrl, authorization).check()) {
            appCtx.removePref(PreferKey.webDavPassword)
            appCtx.toastOnUi(R.string.webdav_application_authorization_error)
            throw WebDavException(appCtx.getString(R.string.webdav_application_authorization_error))
        }
    }

    @Throws(Exception::class)
    suspend fun getBackupNames(): ArrayList<String> {
        val names = arrayListOf<String>()
        authorization?.let {
            val files = WebDav(rootWebDavUrl, it).listFiles()
                .fileOrder(name = { it.displayName }).asReversed()
            files.forEach { webDav ->
                val name = webDav.displayName
                if (name.startsWith("backup")) {
                    names.add(name)
                }
            }
        } ?: throw NoStackTraceException("webDav没有配置")
        return names
    }

    @Throws(WebDavException::class)
    suspend fun restoreWebDav(name: String) {
        authorization?.let {
            val webDav = WebDav(rootWebDavUrl + name, it)
            Backup.clearStartupCache()
            webDav.downloadTo(Backup.zipFilePath, true)
            FileUtils.delete(Backup.backupPath)
            ZipUtils.unZipToPath(File(Backup.zipFilePath), Backup.backupPath)
            Restore.restoreLocked(Backup.backupPath)
        }
    }

    suspend fun hasBackUp(backUpName: String): Boolean {
        authorization?.let {
            val url = "$rootWebDavUrl${backUpName}"
            return WebDav(url, it).exists()
        }
        return false
    }

    suspend fun lastBackUp(): Result<WebDavFile?> {
        return kotlin.runCatching {
            authorization?.let {
                val files = WebDav(rootWebDavUrl, it).listFiles()
                if (NativeCore.available) {
                    val index = NativeCore.latestBackup(
                        Array(files.size) { files[it].displayName.toCharArray() },
                        LongArray(files.size) { files[it].lastModify }
                    )
                    if (index >= -1) return@let files.getOrNull(index)
                }
                files.asReversed().filter { it.displayName.startsWith("backup") }
                    .maxByOrNull { it.lastModify }
            }
        }
    }

    /**
     * webDav备份
     * @param fileName 备份文件名
     */
    @Throws(Exception::class)
    suspend fun backUpWebDav(fileName: String) {
        if (!NetworkUtils.isAvailable()) return
        authorization?.let {
            val putUrl = "$rootWebDavUrl$fileName"
            WebDav(putUrl, it).upload(Backup.zipFilePath)
        }
    }

    /**
     * 获取云端所有背景名称
     */
    private suspend fun getAllBgWebDavFiles(): Result<List<WebDavFile>> {
        return kotlin.runCatching {
            if (!NetworkUtils.isAvailable())
                throw NoStackTraceException("网络未连接")
            authorization.let {
                it ?: throw NoStackTraceException("webDav未配置")
                WebDav(bgWebDavUrl, it).listFiles()
            }
        }
    }

    /**
     * 上传背景图片
     */
    suspend fun upBgs(files: Array<File>) {
        val authorization = authorization ?: return
        if (!NetworkUtils.isAvailable()) return
        val bgWebDavFiles = getAllBgWebDavFiles().getOrThrow()
            .map { it.displayName }
            .toSet()
        files.forEach {
            if (!bgWebDavFiles.contains(it.name) && it.exists()) {
                WebDav("$bgWebDavUrl${it.name}", authorization)
                    .upload(it)
            }
        }
    }

    /**
     * 下载背景图片
     */
    suspend fun downBgs() {
        val authorization = authorization ?: return
        if (!NetworkUtils.isAvailable()) return
        val bgWebDavFiles = getAllBgWebDavFiles().getOrThrow()
            .map { it.displayName }
            .toSet()
    }

    @Suppress("unused")
    suspend fun exportWebDav(byteArray: ByteArray, fileName: String) {
        if (!NetworkUtils.isAvailable()) return
        try {
            authorization?.let {
                // 如果导出的本地文件存在,开始上传
                val putUrl = exportsWebDavUrl + fileName
                WebDav(putUrl, it).upload(byteArray, "text/plain")
            }
        } catch (e: Exception) {
            currentCoroutineContext().ensureActive()
            AppLog.put("WebDav导出失败\n${e.localizedMessage}", e, true)
        }
    }

    suspend fun exportWebDav(uri: Uri, fileName: String) {
        if (!NetworkUtils.isAvailable()) return
        try {
            authorization?.let {
                // 如果导出的本地文件存在,开始上传
                val putUrl = exportsWebDavUrl + fileName
                WebDav(putUrl, it).upload(uri, "text/plain")
            }
        } catch (e: Exception) {
            currentCoroutineContext().ensureActive()
            AppLog.put("WebDav导出失败\n${e.localizedMessage}", e, true)
        }
    }

    suspend fun uploadBookProgress(
        book: Book,
        toast: Boolean = false,
        onSuccess: (() -> Unit)? = null
    ) {
        val authorization = authorization ?: return
        if (!AppConfig.syncBookProgress) return
        if (!NetworkUtils.isAvailable()) return
        try {
            val bookProgress = BookProgress(book)
            val url = getProgressUrl(book.name, book.author)
            WebDav(url, authorization).upload(bookProgress.uploadBytes(), "application/json")
            book.syncTime = System.currentTimeMillis()
            onSuccess?.invoke()
        } catch (e: Exception) {
            currentCoroutineContext().ensureActive()
            AppLog.put("上传进度失败\n${e.localizedMessage}", e, toast)
        }
    }

    suspend fun uploadBookProgress(bookProgress: BookProgress, onSuccess: (() -> Unit)? = null) {
        try {
            val authorization = authorization ?: return
            if (!AppConfig.syncBookProgress) return
            if (!NetworkUtils.isAvailable()) return
            val url = getProgressUrl(bookProgress.name, bookProgress.author)
            WebDav(url, authorization).upload(bookProgress.uploadBytes(), "application/json")
            onSuccess?.invoke()
        } catch (e: Exception) {
            currentCoroutineContext().ensureActive()
            AppLog.put("上传进度失败\n${e.localizedMessage}", e)
        }
    }

    private fun getProgressUrl(name: String, author: String): String {
        return bookProgressUrl + getProgressFileName(name, author)
    }

    private fun getProgressFileName(name: String, author: String): String {
        val key = "${name}_$author"
        if (NativeCore.available) {
            NativeCore.progressFileName(key.toCharArray())?.let { return it.concatToString() }
        }
        return UrlUtil.replaceReservedChar(key.normalizeFileName()) + ".json"
    }

    // Only a missing file permits syncReaderProgress to create remote progress.
    suspend fun getBookProgress(book: Book): BookProgress? {
        val auth = authorization ?: throw WebDavException(appCtx.getString(R.string.webdav_application_authorization_error))
        val url = getProgressUrl(book.name, book.author)
        val bytes = try {
            WebDav(url, auth).download()
        } catch (error: WebDavException) {
            if (error.statusCode == 404) return null
            throw error
        }
        val json = String(bytes)
        require(json.isJson()) { "阅读进度格式错误" }
        val progress = BookProgress.decode(json).getOrThrow()
        require(progress.name == book.name && progress.author == book.author) { "阅读进度与书籍不匹配" }
        return progress
    }

    private fun pendingProgress(files: List<WebDavFile>, books: List<Book>): List<Book> {
        if (files.isEmpty() || books.isEmpty()) return emptyList()
        if (NativeCore.available) {
            NativeCore.progressDownloads(
                Array(files.size) { files[it].displayName.toCharArray() },
                LongArray(files.size) { files[it].lastModify },
                Array(books.size) { "${books[it].name}_${books[it].author}".toCharArray() },
                LongArray(books.size) { books[it].syncTime }
            )?.let { order -> return order.map { books[it] } }
        }
        val byName = files.associateBy { it.displayName }
        return books.filter { book ->
            val file = byName[getProgressFileName(book.name, book.author)]
            file != null && file.lastModify > book.syncTime
        }
    }

    suspend fun downloadAllBookProgress() {
        val authorization = authorization ?: return
        if (!NetworkUtils.isAvailable()) return
        val files = WebDav(bookProgressUrl, authorization).listFiles()
        pendingProgress(files, appDb.bookDao.all).forEach { book ->
            val bookProgress = try {
                getBookProgress(book)
            } catch (error: Exception) {
                currentCoroutineContext().ensureActive()
                AppLog.put("获取书籍进度失败\n${error.localizedMessage}", error)
                return@forEach
            } ?: return@forEach
            if (bookProgress.actionFor(book, ProgressMode.BATCH) == ProgressAction.APPLY) {
                book.durChapterIndex = bookProgress.durChapterIndex
                book.durChapterPos = bookProgress.durChapterPos
                book.durChapterTitle = bookProgress.durChapterTitle
                book.durChapterTime = bookProgress.durChapterTime
                book.syncTime = System.currentTimeMillis()
                appDb.bookDao.update(book)
            }
        }
    }

}
