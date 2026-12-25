package com.farfarfun.funread.ui.book.info.edit

import android.app.Application
import android.database.sqlite.SQLiteConstraintException
import androidx.lifecycle.MutableLiveData
import com.farfarfun.funread.api.BookEdit
import com.farfarfun.funread.api.editedBook
import com.farfarfun.funread.api.publishEdit
import com.farfarfun.funread.api.saveBookEdit
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.entities.Book

class BookInfoEditViewModel(application: Application) : BaseViewModel(application) {
    val bookData = MutableLiveData<Book>()
    val book get() = bookData.value
    private var original: Book? = null
    private var saving = false

    fun loadBook(bookUrl: String) {
        executeLazy { editedBook(bookUrl) }.onSuccess {
            if (it != null) {
                original = it
                bookData.value = it.copy()
            }
        }.start()
    }

    internal fun saveBook(edit: BookEdit, success: () -> Unit) {
        val source = original ?: return
        if (saving) return
        saving = true
        executeLazy { saveBookEdit(source, edit) }.onSuccess {
            original = it
            it.publishEdit()
            bookData.value = it.copy()
            success()
        }.onError {
            if (it is SQLiteConstraintException) {
                AppLog.put("书籍信息保存失败，存在相同书名作者书籍\n$it", it, true)
            } else {
                AppLog.put("书籍信息保存失败\n$it", it, true)
            }
        }.onFinally { saving = false }.start()
    }
}
