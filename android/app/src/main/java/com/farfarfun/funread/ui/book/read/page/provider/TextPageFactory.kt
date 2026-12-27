package com.farfarfun.funread.ui.book.read.page.provider

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.R
import com.farfarfun.funread.api.PagePreview
import com.farfarfun.funread.api.pagePreview
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.book.read.page.ReadView
import com.farfarfun.funread.ui.book.read.page.entities.TextPage

class TextPageFactory(private val view: ReadView) {
    private fun chapter(offset: Int) = if (view.callBack.isInitFinish) ReadBook.textChapter(offset) else null
    private val keepSwipeTip = appCtx.getString(R.string.keep_swipe_tip)

    fun hasPrev() = available(-1)
    fun hasNext() = available(1)
    fun hasNextPlus() = available(2)

    private fun available(relative: Int): Boolean {
        val current = chapter(0)
        return NativeCore.pageAvailable(relative, ReadBook.durPageIndex, current?.pageSize ?: -1,
            current?.isCompleted == true, ReadBook.durChapterIndex, ReadBook.simulatedChapterSize)
    }

    fun move(forward: Boolean): Boolean {
        val current = chapter(0)
        val neighbor = chapter(if (forward) 1 else -1)
        val target = NativeCore.pageTurn(forward, ReadBook.durPageIndex, current?.pageSize ?: -1,
            current?.isCompleted == true, ReadBook.durChapterIndex, ReadBook.simulatedChapterSize,
            neighbor != null, neighbor?.isCompleted == true, view.isScroll)
        when (target) {
            -1 -> return false
            -2 -> if (forward) ReadBook.moveToNextChapter(true, false)
                  else ReadBook.moveToPrevChapter(true, upContentInPlace = false)
            else -> ReadBook.setPageIndex(target)
        }
        view.upContent(resetPageOffset = false)
        return true
    }

    val curPage: TextPage
        get() {
            ReadBook.msg?.let { return TextPage(text = it).format() }
            val current = chapter(0) ?: return TextPage().format()
            return current.getPage(ReadBook.durPageIndex)
                ?: TextPage(title = current.title).apply { textChapter = current }.format()
        }

    val nextPage get() = preview(1)
    val prevPage get() = preview(-1)
    val nextPlusPage get() = preview(2)

    private fun preview(relative: Int): TextPage {
        if (relative != 2) ReadBook.msg?.let { return TextPage(text = it).format() }
        val current = chapter(0)
        val index = ReadBook.durPageIndex
        val target = pagePreview(relative, index, current?.pageSize ?: -1, current?.isCompleted == true)
        val chapter = when (target) {
            PagePreview.Loading -> null
            PagePreview.Current, PagePreview.Title -> current
            PagePreview.PreviousLast -> chapter(-1)
            PagePreview.NextFirst, PagePreview.NextSecond -> chapter(1)
        } ?: return TextPage().format()
        val page = when (target) {
            PagePreview.Current -> chapter.getPage(index + relative)
            PagePreview.PreviousLast -> chapter.lastPage
            PagePreview.NextFirst -> chapter.getPage(0)
            PagePreview.NextSecond -> chapter.getPage(1)
            else -> null
        }
        return page?.removePageAloudSpan()
            ?: if (target == PagePreview.NextSecond) TextPage(text = keepSwipeTip).format()
            else TextPage(title = chapter.title).format()
    }
}
