package com.farfarfun.funread.ui.book.read.page.delegate

import android.view.ViewConfiguration
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.api.turnDuration
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.help.book.isImage
import com.farfarfun.funread.api.scrollOffset
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.book.read.page.ReadView
import com.farfarfun.funread.ui.book.read.page.provider.ChapterProvider

class ScrollPageDelegate(readView: ReadView) : PageDelegate(readView) {

    var noAnim: Boolean = false

    internal var motion: List<Any>? = null
        private set
    private var lastOffset = 0

    private fun startMotion(duration: Int, distance: Int, fling: Boolean) {
        lastOffset = 0
        motion = listOf(++PageDelegate.sequence, duration, distance, fling)
        isRunning = true
        isStarted = true
        readView.invalidate()
    }

    internal fun advance(id: Long, offset: Int, done: Boolean) {
        if (motion?.first() != id) return
        curPage.scroll(offset - lastOffset)
        lastOffset = offset
        if (done && isStarted) finish()
    }

    internal fun drag(delta: Int, first: Boolean, moved: Boolean) {
        if (!first || curPage.longScreenshot) curPage.scroll(delta)
        isRunning = moved
    }

    internal fun release(y: Int, velocity: Int) {
        readView.autoPager.pause()
        val result = checkNotNull(NativeCore.readerFling(y, velocity, viewHeight,
            readView.resources.displayMetrics.density, ViewConfiguration.getScrollFriction()))
        startMotion(result[0], result[1], true)
    }

    override fun onDestroy() {
        if (isStarted) finish()
    }

    override fun abortAnim() {
        readView.isAbortAnim = isStarted
        finish()
    }

    private fun finish() {
        motion = null
        readView.autoPager.resume()
        isStarted = false
        isMoved = false
        isRunning = false
        readView.invalidate()
    }

    override fun nextPageByAnim(animationSpeed: Int) = turn(true, animationSpeed)

    override fun prevPageByAnim(animationSpeed: Int) = turn(false, animationSpeed)

    private fun turn(forward: Boolean, speed: Int) {
        if (readView.isAbortAnim) {
            readView.isAbortAnim = false
            return
        }
        val dy = pageOffset(forward)
        if (noAnim) {
            curPage.scroll(dy)
            return
        }
        startMotion(turnDuration(speed, viewWidth, viewHeight, 0, dy), dy, false)
    }

    /**
     * 计算点击翻页保留一行的滚动距离
     * 图片页使用可视高度作为滚动距离
     */
    private fun pageOffset(forward: Boolean): Int {
        val height = ChapterProvider.visibleHeight
        val top = ChapterProvider.paddingTop
        val book = ReadBook.book
        val page = if (book == null || book.isImage) null else readView.getCurVisiblePage()
        val fullPage = page == null || page.lines.isEmpty() ||
            (book?.getImageStyle()?.equals(Book.imgStyleText, true) != true && page.hasImageOrEmpty())
        val edge = when {
            fullPage -> 0f
            forward -> page!!.lines.last().lineTop
            else -> page!!.lines.first().lineBottom
        }
        return scrollOffset(forward, fullPage, height, top, edge)
    }
}
