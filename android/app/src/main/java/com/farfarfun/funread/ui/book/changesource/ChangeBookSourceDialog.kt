package com.farfarfun.funread.ui.book.changesource

import android.os.Bundle
import androidx.fragment.app.viewModels
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.api.SourceChoice
import com.farfarfun.funread.api.sourceChoice
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.api.open
import com.farfarfun.funread.ui.widget.dialog.WaitDialog

/**
 * 换源界面
 */
class ChangeBookSourceDialog() : SourceDialog(false) {
    constructor(name: String, author: String) : this() {
        arguments = Bundle().apply {
            putString("name", name)
            putString("author", author)
        }
    }

    override val viewModel: ChangeBookSourceViewModel by viewModels()
    private var waitDialog: WaitDialog? = null

    override fun selectSource(searchBook: SearchBook) {
        val previous = oldBookUrl
        when (sourceChoice(callBack?.oldBook?.type ?: 0, searchBook.type, searchBook.bookUrl == previous)) {
            SourceChoice.Ignore -> return
            SourceChoice.Switch -> changeSource(searchBook, previous)
            SourceChoice.Confirm -> confirm(R.string.book_type_different,
                getString(R.string.soure_change_source), false) {
                if (oldBookUrl == previous) changeSource(searchBook, previous)
            }
        }
    }

    private fun changeSource(searchBook: SearchBook, previous: String?) {
        waitDialog?.dismiss()
        val wait = WaitDialog(requireContext()).setText(R.string.load_toc)
        waitDialog = wait
        wait.show()
        val catalog = viewModel.catalog
        requests.start(viewLifecycleOwner.lifecycleScope, { catalog.open(searchBook) }) { result ->
            wait.dismiss()
            if (oldBookUrl != previous) return@start
            result.onSuccess {
                callBack?.changeTo(it.source, it.book, it.chapters)
                dismissAllowingStateLoss()
            }.onFailure { AppLog.put("换源获取目录出错\n$it", it, true) }
        }
        wait.setOnCancelListener { if (waitDialog === wait) requests.cancel() }
    }

    override fun onDestroyView() {
        waitDialog?.dismiss()
        waitDialog = null
        super.onDestroyView()
    }

    interface CallBack {
        val oldBook: Book?
        fun changeTo(source: BookSource, book: Book, toc: List<BookChapter>)
    }

}
