package com.farfarfun.funread.ui.book.changesource

import android.os.Bundle
import android.view.View
import androidx.fragment.app.viewModels
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.utils.toastOnUi


class ChangeChapterSourceDialog() : SourceDialog(true) {
    constructor(name: String, author: String, chapterIndex: Int, chapterTitle: String) : this() {
        arguments = Bundle().apply {
            putString("name", name)
            putString("author", author)
            putInt("chapterIndex", chapterIndex)
            putString("chapterTitle", chapterTitle)
        }
    }

    override val viewModel: ChangeChapterSourceViewModel by viewModels()
    internal val tocAdapter by lazy { ChangeChapterTocAdapter(this) }
    private var request: Coroutine<*>? = null
    private var selected: SearchBook? = null

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        super.onFragmentCreated(view, savedInstanceState)
        tocAdapter.attach()
    }

    override fun onDestroyView() {
        request?.cancel()
        selected = null
        super.onDestroyView()
    }

    internal fun hideChapters() {
        request?.cancel()
        selected = null
        tocAdapter.hide()
    }

    override fun selectSource(searchBook: SearchBook) {
        request?.cancel()
        selected = searchBook
        tocAdapter.show(null, 0)
        val book = searchBook.toBook()
        request = viewModel.getToc(book, { toc: List<BookChapter>, _: BookSource ->
            if (selected !== searchBook) return@getToc
            val current = BookHelp.getDurChapter(viewModel.chapterIndex, viewModel.chapterTitle, toc)
            tocAdapter.show(toc, current)
        }, {
            if (selected === searchBook) tocAdapter.hide()
            AppLog.put("单章换源获取目录出错\n$it", it, true)
        })
    }

    internal fun clickChapter(bookChapter: BookChapter, nextChapterUrl: String?) {
        val source = selected ?: return
        request?.cancel()
        tocAdapter.loading()
        request = viewModel.getContent(source.toBook(), bookChapter, nextChapterUrl, { content ->
            if (selected !== source) return@getContent
            (activity as? CallBack)?.replaceContent(content)
            dismissAllowingStateLoss()
        }, { msg ->
            if (selected === source) {
                tocAdapter.hide()
                toastOnUi(msg)
            }
        })
    }

    interface CallBack : ChangeBookSourceDialog.CallBack {
        fun replaceContent(content: String)
    }
}
