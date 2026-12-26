package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookProgress
import com.farfarfun.funread.help.AppWebDav
import com.farfarfun.funread.help.book.shelfOrder
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonObject
import com.farfarfun.funread.utils.printOnDebug
import java.io.File
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

internal fun webBookshelf(): ReturnData {
    val books = appDb.bookDao.all
    if (books.isEmpty()) return ReturnData().setErrorMsg("还没有添加小说")
    // v1.3.1 exposes sort modes 1–3 over HTTP and ReaderProvider.
    val order = AppConfig.bookshelfSort.takeIf { it in 1..3 } ?: 0
    return ReturnData().setData(books.shelfOrder(order))
}

internal suspend fun writeWebBook(body: String?, delete: Boolean): ReturnData {
    val book = GSON.fromJsonObject<Book>(body).getOrNull() ?: return ReturnData().setErrorMsg("格式不对")
    if (delete) {
        deleteBookRow(book)
    } else {
        saveBookRow(book)
        AppWebDav.uploadBookProgress(book)
    }
    return ReturnData().setData("")
}

internal suspend fun writeWebProgress(body: String?): ReturnData {
    val progress = BookProgress.decode(body).onFailure { it.printOnDebug() }.getOrNull()
        ?: return ReturnData().setErrorMsg("格式不对")
    val book = saveWebProgress(progress) ?: return ReturnData().setErrorMsg("格式不对")
    AppWebDav.uploadBookProgress(progress) {
        progress.markSynced(book.bookUrl, book.origin, System.currentTimeMillis())
    }
    return ReturnData().setData("")
}

internal suspend fun importWebBook(name: String?, path: String?): ReturnData {
    if (name == null) return ReturnData().setErrorMsg("fileName 不能为空")
    if (path == null) return ReturnData().setErrorMsg("fileData 不能为空")
    val context = currentCoroutineContext()
    return try {
        // NanoHTTPD has already removed the multipart envelope from the temporary file.
        val upload = File(path)
        val size = upload.length()
        storeBookStream(upload.inputStream(), name, importBook = true, context = context, expectedSize = size)
        ReturnData().setData(true)
    } catch (_: SecurityException) {
        ReturnData().setErrorMsg("需重新设置书籍保存位置!")
    } catch (error: Exception) {
        context.ensureActive()
        ReturnData().setErrorMsg("保存书籍错误\n${error.localizedMessage}")
    }
}
