package com.farfarfun.funread.ui.book.read.page.delegate

import com.farfarfun.funread.ui.book.read.page.ReadView
import com.farfarfun.funread.ui.book.read.page.entities.PageDirection
import com.farfarfun.funread.utils.canvasrecorder.CanvasRecorderFactory
import com.farfarfun.funread.utils.screenshot

abstract class RecordedPageDelegate(readView: ReadView) : HorizontalPageDelegate(readView) {
    protected var curRecorder = CanvasRecorderFactory.create()
    protected var prevRecorder = CanvasRecorderFactory.create()
    protected var nextRecorder = CanvasRecorderFactory.create()

    override fun setBitmap() {
        when (mDirection) {
            PageDirection.PREV -> {
                prevPage.screenshot(prevRecorder)
                curPage.capturePage { screenshot(curRecorder) }
            }

            PageDirection.NEXT -> {
                nextPage.screenshot(nextRecorder)
                curPage.capturePage { screenshot(curRecorder) }
            }

            else -> Unit
        }
    }

    override fun upRecorder() {
        curRecorder.recycle()
        prevRecorder.recycle()
        nextRecorder.recycle()
        curRecorder = CanvasRecorderFactory.create()
        prevRecorder = CanvasRecorderFactory.create()
        nextRecorder = CanvasRecorderFactory.create()
    }

    override fun onDestroy() {
        super.onDestroy()
        prevRecorder.recycle()
        curRecorder.recycle()
        nextRecorder.recycle()
    }

}
