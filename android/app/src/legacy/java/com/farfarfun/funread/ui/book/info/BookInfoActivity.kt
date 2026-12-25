package com.farfarfun.funread.ui.book.info

import android.annotation.SuppressLint
import android.os.Build
import android.os.Bundle
import android.view.MotionEvent
import android.view.Menu
import android.view.MenuItem
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.databinding.ActivityBookInfoBinding
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.book.isWebFile
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.theme.accentColor
import com.farfarfun.funread.lib.theme.backgroundColor
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.lib.theme.getPrimaryTextColor
import com.farfarfun.funread.model.BookCover
import com.farfarfun.funread.utils.ColorUtils
import com.farfarfun.funread.utils.ConvertUtils
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.applyNavigationBarPadding
import com.farfarfun.funread.utils.gone
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import com.farfarfun.funread.utils.visible
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class BookInfoActivity : BookInfoHost<ActivityBookInfoBinding>() {
    private var editMenuItem: MenuItem? = null

    override fun onCompatCreateOptionsMenu(menu: Menu): Boolean {
        menuInflater.inflate(R.menu.book_info, menu)
        editMenuItem = menu.findItem(R.id.menu_edit)
        editMenuItem?.isVisible = viewModel.inBookshelf
        return super.onCompatCreateOptionsMenu(menu)
    }

    override fun onMenuOpened(featureId: Int, menu: Menu): Boolean {
        prepareBookActions(menu)
        return super.onMenuOpened(featureId, menu)
    }

    override val binding by viewBinding(ActivityBookInfoBinding::inflate)

    @SuppressLint("PrivateResource")
    override fun onActivityCreated(savedInstanceState: Bundle?) {
        binding.titleBar.setBackgroundResource(R.color.transparent)
        binding.refreshLayout?.setColorSchemeColors(accentColor)
        binding.arcView.setBgColor(backgroundColor)
        binding.llInfo.setBackgroundColor(backgroundColor)
        binding.flAction.setBackgroundColor(bottomBackground)
        binding.flAction.applyNavigationBarPadding()
        binding.tvShelf.setTextColor(getPrimaryTextColor(ColorUtils.isColorLight(bottomBackground)))
        binding.tvToc.text = getString(R.string.toc_s, getString(R.string.loading))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N_MR1) {
            binding.tvIntro.revealOnFocusHint = false
        }
        super.onActivityCreated(savedInstanceState)
        binding.run {
            ivCover.setOnClickListener { detailAction("cover") }
            ivCover.setOnLongClickListener { detailAction("photo"); true }
            tvRead.setOnClickListener { detailAction("read") }
            tvShelf.setOnClickListener { detailAction("shelf") }
            tvOrigin.setOnClickListener { detailAction("origin") }
            tvChangeSource.setOnClickListener { detailAction("source") }
            tvTocView.setOnClickListener { detailAction("toc") }
            tvChangeGroup.setOnClickListener { detailAction("group") }
            tvAuthor.setOnClickListener { detailAction("author") }
            tvName.setOnClickListener { detailAction("name") }
            refreshLayout?.setOnRefreshListener {
                refreshLayout.isRefreshing = false
                detailAction("refresh")
            }
        }
    }

    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        if (ev.action == MotionEvent.ACTION_DOWN) {
            currentFocus?.let {
                if (it === binding.tvIntro && binding.tvIntro.hasSelection()) {
                    it.clearFocus()
                }
            }
        }
        return super.dispatchTouchEvent(ev)
    }

    override fun showBook(book: Book) = binding.run {
        showCover(book)
        tvName.text = book.name
        tvAuthor.text = getString(R.string.author_show, book.getRealAuthor())
        tvOrigin.text = getString(R.string.origin_show, book.originName)
        tvLasted.text = getString(R.string.lasted_show, book.latestChapterTitle)
        tvIntro.text = book.getDisplayIntro()
        llToc?.visible(!book.isWebFile)
        upTvBookshelf()
        upKinds(book)
        upGroup(book.group)
    }

    private fun upKinds(book: Book) = binding.run {
        lifecycleScope.launch {
            var kinds = book.getKindList()
            if (book.isLocal) {
                withContext(IO) {
                    val size = FileDoc.fromFile(book.bookUrl).size
                    if (size > 0) {
                        kinds = kinds.toMutableList()
                        kinds.add(ConvertUtils.formatFileSize(size))
                    }
                }
            }
            if (kinds.isEmpty()) {
                lbKind.gone()
            } else {
                lbKind.visible()
                lbKind.setLabels(kinds)
            }
        }
    }

    override fun showCover(book: Book) {
        binding.ivCover.load(book.getDisplayCover(), book.name, book.author, false, book.origin) {
            if (!AppConfig.isEInkMode) {
                BookCover.loadBlur(this, book.getDisplayCover(), false, book.origin)
                    .into(binding.bgBook)
            }
        }
    }

    override fun upLoading(isLoading: Boolean, chapterList: List<BookChapter>?) {
        when {
            isLoading -> {
                binding.tvToc.text = getString(R.string.toc_s, getString(R.string.loading))
            }

            chapterList.isNullOrEmpty() -> {
                binding.tvToc.text = getString(
                    R.string.toc_s,
                    getString(R.string.error_load_toc)
                )
            }

            else -> {
                book?.let {
                    binding.tvToc.text = getString(R.string.toc_s, it.durChapterTitle)
                    binding.tvLasted.text = getString(R.string.lasted_show, it.latestChapterTitle)
                }
            }
        }
    }

    override fun upTvBookshelf() {
        if (viewModel.inBookshelf) {
            binding.tvShelf.text = getString(R.string.remove_from_bookshelf)
        } else {
            binding.tvShelf.text = getString(R.string.add_to_bookshelf)
        }
        editMenuItem?.isVisible = viewModel.inBookshelf
    }

    override fun upGroup(groupId: Long) {
        viewModel.loadGroup(groupId) {
            if (it.isNullOrEmpty()) {
                binding.tvGroup.text = if (book?.isLocal == true) {
                    getString(R.string.group_s, getString(R.string.local_no_group))
                } else {
                    getString(R.string.group_s, getString(R.string.no_group))
                }
            } else {
                binding.tvGroup.text = getString(R.string.group_s, it)
            }
        }
    }

}
