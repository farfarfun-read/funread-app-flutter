package com.farfarfun.funread.ui.main.bookshelf

import android.app.Application
import androidx.lifecycle.MutableLiveData
import androidx.lifecycle.viewModelScope
import com.farfarfun.funread.R
import com.farfarfun.funread.api.SourceLookup
import com.farfarfun.funread.api.addShelfUrls
import com.farfarfun.funread.api.exportShelf
import com.farfarfun.funread.api.importShelf
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.plus
import java.io.File

class BookshelfViewModel(application: Application) : BaseViewModel(application) {
    val addBookProgressLiveData = MutableLiveData(-1)
    private val lookup = SourceLookup(viewModelScope + IO) { active ->
        if (!active) addBookProgressLiveData.postValue(-1)
    }

    fun cancelAdd() = lookup.stop()

    fun addBookByUrl(bookUrls: String) {
        lookup.start {
            try {
                val count = addShelfUrls(bookUrls, addBookProgressLiveData::postValue)
                ensureActive()
                if (count > 0) context.toastOnUi(R.string.success) else context.toastOnUi("添加网址失败")
            } catch (e: Exception) {
                ensureActive()
                AppLog.put("添加网址出错\n${e.localizedMessage}", e, true)
            }
        }
    }

    fun exportBookshelf(books: List<Book>?, success: (file: File) -> Unit) {
        execute {
            exportShelf(context.filesDir, books)
        }.onSuccess {
            success(it)
        }.onError {
            context.toastOnUi("导出书籍出错\n${it.localizedMessage}")
        }
    }

    fun importBookshelf(str: String, groupId: Long) {
        execute {
            importShelf(str, groupId, AppConfig.threadCount) { context.toastOnUi(it) }
        }.onSuccess {
            context.toastOnUi(R.string.success)
        }.onError {
            context.toastOnUi(it.localizedMessage ?: "ERROR")
        }
    }
}
