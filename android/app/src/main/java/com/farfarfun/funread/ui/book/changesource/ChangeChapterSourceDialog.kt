package com.farfarfun.funread.ui.book.changesource

import android.os.Bundle
import android.view.View
import androidx.activity.addCallback
import androidx.core.view.isVisible
import androidx.fragment.app.viewModels
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.databinding.DialogChapterChangeSourceBinding
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.lib.theme.elevation
import com.farfarfun.funread.utils.gone
import com.farfarfun.funread.utils.toastOnUi
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import com.farfarfun.funread.utils.visible


class ChangeChapterSourceDialog() : SourceDialog(R.layout.dialog_chapter_change_source) {
    constructor(name: String, author: String, chapterIndex: Int, chapterTitle: String) : this() {
        arguments = Bundle().apply {
            putString("name", name)
            putString("author", author)
            putInt("chapterIndex", chapterIndex)
            putString("chapterTitle", chapterTitle)
        }
    }

    private val binding by viewBinding(DialogChapterChangeSourceBinding::bind)
    override val viewModel: ChangeChapterSourceViewModel by viewModels()
    internal val tocAdapter by lazy { ChangeChapterTocAdapter(this) }
    private val contentSuccess: (content: String) -> Unit = {
        binding.loadingToc.gone()
        (activity as? CallBack)?.replaceContent(it)
        dismissAllowingStateLoss()
    }
    private var searchBook: SearchBook? = null

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        super.onFragmentCreated(view, savedInstanceState)
        binding.ivHideToc.setOnClickListener {
            binding.clToc.gone()
        }
        binding.flHideToc.elevation = requireContext().elevation
        activity?.onBackPressedDispatcher?.addCallback(viewLifecycleOwner) {
            if (binding.clToc.isVisible) {
                binding.clToc.gone()
                return@addCallback
            }
            dismissAllowingStateLoss()
        }
    }

    override fun selectSource(searchBook: SearchBook) {
        this.searchBook = searchBook
        tocAdapter.show(null, 0)
        binding.clToc.visible()
        binding.loadingToc.visible()
        val book = searchBook.toBook()
        viewModel.getToc(book, { toc: List<BookChapter>, _: BookSource ->
            val current = BookHelp.getDurChapter(viewModel.chapterIndex, viewModel.chapterTitle, toc)
            binding.loadingToc.gone()
            tocAdapter.show(toc, current)
        }, {
            binding.clToc.gone()
            AppLog.put("单章换源获取目录出错\n$it", it, true)
        })
    }

    internal fun clickChapter(bookChapter: BookChapter, nextChapterUrl: String?) {
        searchBook?.let {
            binding.loadingToc.visible()
            viewModel.getContent(it.toBook(), bookChapter, nextChapterUrl, contentSuccess) { msg ->
                binding.loadingToc.gone()
                binding.clToc.gone()
                toastOnUi(msg)
            }
        }
    }

    interface CallBack : ChangeBookSourceDialog.CallBack {
        fun replaceContent(content: String)
    }
}
