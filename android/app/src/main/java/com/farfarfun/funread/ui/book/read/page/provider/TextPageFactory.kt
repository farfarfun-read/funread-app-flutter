package com.farfarfun.funread.ui.book.read.page.provider

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.R
import com.farfarfun.funread.api.PagePreview
import com.farfarfun.funread.api.pageAvailable
import com.farfarfun.funread.api.pagePreview
import com.farfarfun.funread.api.pageTurn
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.book.read.page.api.DataSource
import com.farfarfun.funread.ui.book.read.page.api.PageFactory
import com.farfarfun.funread.ui.book.read.page.entities.TextPage

class TextPageFactory(dataSource: DataSource) : PageFactory<TextPage>(dataSource) {

    private val keepSwipeTip = appCtx.getString(R.string.keep_swipe_tip)

    override fun hasPrev() = available(-1)
    override fun hasNext() = available(1)
    override fun hasNextPlus() = available(2)

    private fun available(relative: Int) = with(dataSource) {
        val chapter = currentChapter
        pageAvailable(relative, pageIndex, chapter?.pageSize ?: -1, chapter?.isCompleted == true,
            if (relative < 0) hasPrevChapter() else hasNextChapter())
    }

    override fun moveToFirst() {
        ReadBook.setPageIndex(0)
    }

    override fun moveToLast() = with(dataSource) {
        currentChapter?.let {
            if (it.pageSize == 0) {
                ReadBook.setPageIndex(0)
            } else {
                ReadBook.setPageIndex(it.pageSize.minus(1))
            }
        } ?: ReadBook.setPageIndex(0)
    }

    override fun moveToNext(upContent: Boolean) = move(true, upContent)

    override fun moveToPrev(upContent: Boolean) = move(false, upContent)

    private fun move(forward: Boolean, update: Boolean): Boolean = with(dataSource) {
        val index = pageIndex
        val current = currentChapter
        val neighbor = if (forward) nextChapter else prevChapter
        val hasNeighbor = if (forward) hasNextChapter() else hasPrevChapter()
        val action = pageTurn(forward, index, current?.pageSize ?: -1, current?.isCompleted == true,
            hasNeighbor, neighbor != null, neighbor?.isCompleted == true, isScroll)
        when (action) {
            1 -> ReadBook.setPageIndex(if (forward) index + 1 else index - 1)
            2 -> if (forward) ReadBook.moveToNextChapter(update, false)
                 else ReadBook.moveToPrevChapter(update, upContentInPlace = false)
            else -> return@with false
        }
        if (update) upContent(resetPageOffset = false)
        true
    }

    override val curPage: TextPage
        get() = with(dataSource) {
            ReadBook.msg?.let {
                return@with TextPage(text = it).format()
            }
            currentChapter?.let {
                return@with it.getPage(pageIndex)
                    ?: TextPage(title = it.title).apply { textChapter = it }.format()
            }
            return TextPage().format()
        }

    override val nextPage get() = preview(1)
    override val prevPage get() = preview(-1)
    override val nextPlusPage get() = preview(2)

    private fun preview(relative: Int): TextPage = with(dataSource) {
        if (relative != 2) ReadBook.msg?.let { return@with TextPage(text = it).format() }
        val current = currentChapter
        val index = pageIndex
        val target = pagePreview(relative, index, current?.pageSize ?: -1, current?.isCompleted == true)
        val chapter = when (target) {
            PagePreview.Loading -> null
            PagePreview.Current, PagePreview.Title -> current
            PagePreview.PreviousLast -> prevChapter
            PagePreview.NextFirst, PagePreview.NextSecond -> nextChapter
        } ?: return@with TextPage().format()
        val page = when (target) {
            PagePreview.Current -> chapter.getPage(index + relative)
            PagePreview.PreviousLast -> chapter.lastPage
            PagePreview.NextFirst -> chapter.getPage(0)
            PagePreview.NextSecond -> chapter.getPage(1)
            else -> null
        }
        page?.removePageAloudSpan()
            ?: if (target == PagePreview.NextSecond) TextPage(text = keepSwipeTip).format()
            else TextPage(title = chapter.title).format()
    }
}
