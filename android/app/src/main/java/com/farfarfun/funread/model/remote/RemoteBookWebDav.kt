package com.farfarfun.funread.model.remote

import android.net.Uri
import com.farfarfun.funread.constant.AppPattern.FileKind
import com.farfarfun.funread.constant.AppPattern.fileKind
import com.farfarfun.funread.api.acceptUpload
import com.farfarfun.funread.api.inImportRoot
import com.farfarfun.funread.api.storeBookStream
import com.farfarfun.funread.api.uploadLocalBook
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.webdav.Authorization
import com.farfarfun.funread.lib.webdav.WebDav
import com.farfarfun.funread.lib.webdav.WebDavFile
import com.farfarfun.funread.utils.NetworkUtils
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlin.coroutines.coroutineContext

class RemoteBookWebDav(
    val rootBookUrl: String,
    val authorization: Authorization,
    val serverID: Long? = null
) : RemoteBookManager() {

    init {
        runBlocking {
            WebDav(rootBookUrl, authorization).makeAsDir()
        }
    }


    @Throws(Exception::class)
    override suspend fun getRemoteBookList(path: String): MutableList<RemoteBook> {
        if (!NetworkUtils.isAvailable()) throw NoStackTraceException("网络不可用")
        require(inImportRoot(rootBookUrl, path)) { "远程文件夹已变更" }
        val remoteBooks = mutableListOf<RemoteBook>()
        //读取文件列表
        val remoteWebDavFileList: List<WebDavFile> = WebDav(path, authorization).listFiles()
        //转化远程文件信息到本地对象
        remoteWebDavFileList.forEach { webDavFile ->
            if (webDavFile.isDir
                || fileKind(webDavFile.displayName) != FileKind.UNKNOWN
            ) {
                //扩展名符合阅读的格式则认为是书籍
                remoteBooks.add(RemoteBook(webDavFile))
            }
        }
        return remoteBooks
    }

    override suspend fun getRemoteBook(path: String): RemoteBook? {
        if (!NetworkUtils.isAvailable()) throw NoStackTraceException("网络不可用")
        require(inImportRoot(rootBookUrl, path)) { "远程地址已变更" }
        val webDavFile = WebDav(path, authorization).getWebDavFile()
            ?: return null
        return RemoteBook(webDavFile)
    }

    override suspend fun downloadRemoteBook(remoteBook: RemoteBook): Uri {
        val storage = AppConfig.defaultBookTreeUri ?: throw NoStackTraceException("没有设置书籍保存位置!")
        return storeBookStream(openRemoteFile(remoteBook), remoteBook.filename, storage,
            context = coroutineContext, expectedSize = remoteBook.size).first
    }

    internal suspend fun openRemoteFile(remoteBook: RemoteBook): java.io.InputStream {
        if (!NetworkUtils.isAvailable()) throw NoStackTraceException("网络不可用")
        require(!remoteBook.isDir && inImportRoot(rootBookUrl, remoteBook.path)) { "远程地址已变更" }
        return WebDav(remoteBook.path, authorization).downloadInputStream()
    }

    override suspend fun upload(book: Book) {
        if (!NetworkUtils.isAvailable()) throw NoStackTraceException("网络不可用")
        val previous = book.copy()
        val saved = withContext(IO) { uploadLocalBook(previous) {} }
        if (book.bookUrl == previous.bookUrl && book.origin == previous.origin) book.acceptUpload(saved)
    }

    override suspend fun delete(remoteBookUrl: String) {
        if (!NetworkUtils.isAvailable()) throw NoStackTraceException("网络不可用")
        require(inImportRoot(rootBookUrl, remoteBookUrl)) { "远程地址已变更" }
        WebDav(remoteBookUrl, authorization).delete()
    }

}
