package com.farfarfun.funread.ui.book.read.page

import android.view.ViewConfiguration
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.api.turnDuration
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.help.book.isImage
import com.farfarfun.funread.api.scrollOffset
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.PageAnim
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.ui.book.read.page.entities.PageDirection
import com.farfarfun.funread.ui.book.read.page.provider.ChapterProvider

// Holds a pending page change until Flutter confirms that its final frame was reached.
internal class ReaderMotion(private val readView: ReadView) {
    private var id = 0L
    private var lastOffset = 0
    private var dragging = false
    private var cancel = false
    private var speed = 0
    private var drag: List<*>? = null
    var direction = PageDirection.NONE
        private set
    var scroll: List<Any>? = null
        private set
    var interrupted = false
        private set
    val running get() = dragging || scroll != null || direction != PageDirection.NONE

    fun frame(): Map<String, Any> = buildMap {
        put("id", id)
        put("width", readView.width)
        put("height", readView.height)
        put("forward", direction == PageDirection.NEXT)
        put("mode", readView.mode)
        put("speed", speed)
        put("press", listOf(readView.startX, readView.startY))
        drag?.let { put("drag", it) }
    }

    fun stop(commit: Boolean = false) {
        val page = direction
        val apply = commit && speed > 0 && !cancel
        if (scroll != null) readView.autoPager.resume()
        scroll = null
        direction = PageDirection.NONE
        dragging = false
        speed = 0
        drag = null
        cancel = false
        if (apply) readView.fillPage(page)
        readView.invalidate()
    }

    fun press() {
        interrupted = scroll != null || speed > 0
        stop(commit = true)
        if (readView.isScroll) readView.autoPager.resume()
    }

    fun settled(sequence: Long) {
        if (sequence == id && speed > 0) stop(commit = true)
    }

    private fun begin(page: PageDirection): Boolean {
        if (page == PageDirection.NEXT && !readView.pageFactory.hasNext()) {
            readView.callBack.autoPageStop()
            readView.pageNotice(R.string.no_next_page)
            return false
        }
        if (page == PageDirection.PREV && !readView.pageFactory.hasPrev()) {
            readView.pageNotice(R.string.no_prev_page)
            return false
        }
        id++
        direction = page
        readView.invalidate()
        return true
    }

    fun preview(movement: List<*>) {
        if (running || readView.isScroll) return
        if (begin(if ((movement[0] as Int) < 0) PageDirection.PREV else PageDirection.NEXT)) drag = movement
    }

    fun dragScroll(delta: Int, first: Boolean, moved: Boolean) {
        if (!readView.isScroll) return
        dragging = moved
        if (!first || readView.curPage.longScreenshot) readView.curPage.scroll(delta)
    }

    fun release(args: List<*>) {
        if (readView.isScroll && args.size == 2) {
            readView.autoPager.pause()
            val result = checkNotNull(NativeCore.readerFling(args[0] as Int, args[1] as Int,
                readView.height, readView.resources.displayMetrics.density, ViewConfiguration.getScrollFriction()))
            startScroll(result[0], result[1], true)
        } else if (direction != PageDirection.NONE && args.size == 5 && speed == 0) {
            drag = args
            cancel = kotlin.math.abs(args[0] as Int) == 2
            animate(300)
        }
    }

    fun turn(page: PageDirection, duration: Int) {
        if (running || page == PageDirection.NONE) return
        if (!readView.isScroll) {
            if (begin(page)) animate(duration)
        } else if (interrupted) {
            interrupted = false
        } else {
            val distance = pageOffset(page == PageDirection.NEXT)
            if (AppConfig.noAnimScrollPage) readView.curPage.scroll(distance)
            else startScroll(turnDuration(duration, readView.width, readView.height, 0, distance), distance, false)
        }
    }

    private fun animate(duration: Int) {
        speed = duration
        if (readView.mode !in PageAnim.coverPageAnim..PageAnim.simulationPageAnim) stop(commit = true)
        else readView.invalidate()
    }

    private fun startScroll(duration: Int, distance: Int, fling: Boolean) {
        lastOffset = 0
        dragging = false
        scroll = listOf(++id, duration, distance, fling)
        readView.invalidate()
    }

    fun advance(sequence: Long, offset: Int, done: Boolean) {
        if (scroll == null || id != sequence) return
        readView.curPage.scroll(offset - lastOffset)
        lastOffset = offset
        if (done && scroll != null) stop()
    }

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
