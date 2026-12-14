package com.farfarfun.funread.ui.book.read.page.provider

import com.farfarfun.funread.R
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.book.read.page.api.DataSource
import com.farfarfun.funread.ui.book.read.page.api.PageFactory
import com.farfarfun.funread.ui.book.read.page.entities.TextPage
import splitties.init.appCtx

class TextPageFactory(dataSource: DataSource) : PageFactory<TextPage>(dataSource) {

    private val keepSwipeTip = appCtx.getString(R.string.keep_swipe_tip)

    override fun hasPrev(): Boolean = with(dataSource) {
        return hasPrevChapter() || pageIndex > 0
    }

    override fun hasNext(): Boolean = with(dataSource) {
        return hasNextChapter() || (currentChapter != null && currentChapter?.isLastIndex(pageIndex) != true)
    }

    override fun hasNextPlus(): Boolean = with(dataSource) {
        return hasNextChapter() || pageIndex < (currentChapter?.pageSize ?: 1) - 2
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
        val action = if (NativeCore.available) {
            NativeCore.pageTurn(forward, index, current?.pageSize ?: -1, current?.isCompleted == true,
                hasNeighbor, neighbor != null, neighbor?.isCompleted == true, isScroll)
        } else legacyPageTurn(forward, index, current?.pageSize ?: -1, current?.isCompleted == true,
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

    override val nextPage: TextPage
        get() = with(dataSource) {
            ReadBook.msg?.let {
                return@with TextPage(text = it).format()
            }
            currentChapter?.let {
                val pageIndex = pageIndex
                if (pageIndex < it.pageSize - 1) {
                    return@with it.getPage(pageIndex + 1)?.removePageAloudSpan()
                        ?: TextPage(title = it.title).format()
                }
                if (!it.isCompleted) {
                    return@with TextPage(title = it.title).format()
                }
            }
            nextChapter?.let {
                return@with it.getPage(0)?.removePageAloudSpan()
                    ?: TextPage(title = it.title).format()
            }
            return TextPage().format()
        }

    override val prevPage: TextPage
        get() = with(dataSource) {
            ReadBook.msg?.let {
                return@with TextPage(text = it).format()
            }
            currentChapter?.let {
                val pageIndex = pageIndex
                if (pageIndex > 0) {
                    return@with it.getPage(pageIndex - 1)?.removePageAloudSpan()
                        ?: TextPage(title = it.title).format()
                }
                if (!it.isCompleted) {
                    return@with TextPage(title = it.title).format()
                }
            }
            prevChapter?.let {
                return@with it.lastPage?.removePageAloudSpan()
                    ?: TextPage(title = it.title).format()
            }
            return TextPage().format()
        }

    override val nextPlusPage: TextPage
        get() = with(dataSource) {
            currentChapter?.let {
                val pageIndex = pageIndex
                if (pageIndex < it.pageSize - 2) {
                    return@with it.getPage(pageIndex + 2)?.removePageAloudSpan()
                        ?: TextPage(title = it.title).format()
                }
                if (!it.isCompleted) {
                    return@with TextPage(title = it.title).format()
                }
                nextChapter?.let { nc ->
                    if (pageIndex < it.pageSize - 1) {
                        return@with nc.getPage(0)?.removePageAloudSpan()
                            ?: TextPage(title = nc.title).format()
                    }
                    return@with nc.getPage(1)?.removePageAloudSpan()
                        ?: TextPage(text = keepSwipeTip).format()
                }
            }
            return TextPage().format()
        }
}


internal fun legacyPageTurn(
    forward: Boolean, index: Int, pages: Int, complete: Boolean, hasNeighbor: Boolean,
    loaded: Boolean, neighborComplete: Boolean, scroll: Boolean
): Int {
    val missing = pages < 0
    if (forward) {
        val last = complete && index >= pages - 1
        if (!hasNeighbor && (missing || last)) return 0
        if (missing || last) {
            if ((missing || scroll) && !loaded) return 0
            return 2
        }
        if (index < 0 || index >= pages - 1) return 0
        return 1
    }
    if (!hasNeighbor && index <= 0) return 0
    if (index <= 0) {
        if (missing && !loaded) return 0
        if (loaded && !neighborComplete) return 0
        return 2
    }
    return if (missing) 0 else 1
}
