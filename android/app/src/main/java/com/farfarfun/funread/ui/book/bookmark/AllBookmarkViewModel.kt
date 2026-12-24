package com.farfarfun.funread.ui.book.bookmark

import android.app.Application
import android.net.Uri
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.api.BookmarkApi
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.createFileIfNotExist
import com.farfarfun.funread.utils.openOutputStream
import com.farfarfun.funread.utils.toastOnUi
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class AllBookmarkViewModel(application: Application) : BaseViewModel(application) {


    /**
     * 导出书签
     */
    fun exportBookmark(treeUri: Uri) {
        execute {
            val dateFormat = SimpleDateFormat("yyMMddHHmmss", Locale.getDefault())
            val fileName = "bookmark-${dateFormat.format(Date())}.json"
            val dirDoc = FileDoc.fromUri(treeUri, true)
            dirDoc.createFileIfNotExist(fileName).openOutputStream().getOrThrow().use {
                BookmarkApi.writeJson(it)
            }
        }.onError {
            AppLog.put("导出失败\n${it.localizedMessage}", it, true)
        }.onSuccess {
            context.toastOnUi("导出成功")
        }
    }


    var pendingMarkdown: String? = null

    fun exportBookmarkMd(treeUri: Uri, markdown: String? = null) {
        execute {
            val dateFormat = SimpleDateFormat("yyMMddHHmmss", Locale.getDefault())
            val fileName = "bookmark-${dateFormat.format(Date())}.md"
            val dirDoc = FileDoc.fromUri(treeUri, true)
            val fileDoc = dirDoc.createFileIfNotExist(fileName).openOutputStream().getOrThrow()
            fileDoc.use { outputStream ->
                if (markdown != null) {
                    outputStream.write(markdown.toByteArray())
                    return@use
                }
                BookmarkApi.writeLegacyMarkdown(outputStream)
            }
        }.onError {
            AppLog.put("导出失败\n${it.localizedMessage}", it, true)
        }.onSuccess {
            context.toastOnUi("导出成功")
        }
    }

}