package com.farfarfun.funread.model.remote

import android.net.Uri
import com.farfarfun.funread.constant.AppPattern.FileKind
import com.farfarfun.funread.constant.AppPattern.fileKind
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.help.book.update
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.webdav.Authorization
import com.farfarfun.funread.lib.webdav.WebDav
import com.farfarfun.funread.lib.webdav.WebDavFile
import com.farfarfun.funread.model.analyzeRule.CustomUrl
import com.farfarfun.funread.model.localBook.LocalBook
import com.farfarfun.funread.utils.NetworkUtils
import com.farfarfun.funread.utils.isContentScheme
import kotlinx.coroutines.runBlocking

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
        val webDavFile = WebDav(path, authorization).getWebDavFile()
            ?: return null
        return RemoteBook(webDavFile)
    }

    override suspend fun downloadRemoteBook(remoteBook: RemoteBook): Uri = downloadRemoteBook(remoteBook, null)

    internal suspend fun downloadRemoteBook(remoteBook: RemoteBook, owner: Book?): Uri {
        AppConfig.defaultBookTreeUri
            ?: throw NoStackTraceException("没有设置书籍保存位置!")
        return openRemoteFile(remoteBook).let { inputStream ->
            if (owner == null) LocalBook.saveBookFile(inputStream, remoteBook.filename)
            else LocalBook.restoreBookFile(owner, inputStream)
        }
    }

    internal suspend fun openRemoteFile(remoteBook: RemoteBook): java.io.InputStream {
        if (!NetworkUtils.isAvailable()) throw NoStackTraceException("网络不可用")
        return WebDav(remoteBook.path, authorization).downloadInputStream()
    }

    override suspend fun upload(book: Book) {
        if (!NetworkUtils.isAvailable()) throw NoStackTraceException("网络不可用")
        val localBookUri = Uri.parse(book.bookUrl)
        val putUrl = "$rootBookUrl${book.originName}"
        val webDav = WebDav(putUrl, authorization)
        if (localBookUri.isContentScheme()) {
            webDav.upload(localBookUri)
        } else {
            webDav.upload(localBookUri.path!!)
        }
        book.origin = BookType.webDavTag + CustomUrl(putUrl)
            .putAttribute("serverID", serverID)
            .toString()
        book.update()
    }

    override suspend fun delete(remoteBookUrl: String) {
        if (!NetworkUtils.isAvailable()) throw NoStackTraceException("网络不可用")
        WebDav(remoteBookUrl, authorization).delete()
    }

}
