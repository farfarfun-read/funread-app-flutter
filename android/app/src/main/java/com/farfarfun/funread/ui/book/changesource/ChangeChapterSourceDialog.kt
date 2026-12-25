package com.farfarfun.funread.ui.book.changesource

import android.os.Bundle
import android.view.View
import androidx.fragment.app.viewModels
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.entities.BookChapter
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.api.SourceEdition
import com.farfarfun.funread.api.open
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.help.book.BookHelp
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
    private var selected: SourceEdition? = null

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        super.onFragmentCreated(view, savedInstanceState)
        tocAdapter.attach()
    }

    override fun onDestroyView() {
        requests.cancel()
        selected = null
        super.onDestroyView()
    }

    internal fun hideChapters() {
        requests.cancel()
        selected = null
        tocAdapter.hide()
    }

    override fun selectSource(searchBook: SearchBook) {
        selected = null
        tocAdapter.show(null, 0)
        val catalog = viewModel.catalog
        requests.start(viewLifecycleOwner.lifecycleScope, { catalog.open(searchBook) }) { result ->
            result.onSuccess {
                selected = it
                val current = BookHelp.getDurChapter(viewModel.chapterIndex, viewModel.chapterTitle, it.chapters)
                tocAdapter.show(it.chapters, current)
            }.onFailure {
                tocAdapter.hide()
                AppLog.put("单章换源获取目录出错\n$it", it, true)
            }
        }
    }

    internal fun clickChapter(bookChapter: BookChapter, nextChapterUrl: String?) {
        val edition = selected ?: return
        tocAdapter.loading()
        requests.start(viewLifecycleOwner.lifecycleScope, { edition.content(bookChapter, nextChapterUrl) }) { result ->
            result.onSuccess {
                (activity as? CallBack)?.replaceContent(it)
                dismissAllowingStateLoss()
            }.onFailure {
                selected = null
                tocAdapter.hide()
                toastOnUi(it.localizedMessage ?: "获取正文出错")
            }
        }
    }

    interface CallBack : ChangeBookSourceDialog.CallBack {
        fun replaceContent(content: String)
    }
}
