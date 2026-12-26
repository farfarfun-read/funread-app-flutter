package com.farfarfun.funread.ui.book.read.page.delegate

import android.graphics.Canvas
import com.farfarfun.funread.ui.book.read.page.ReadView

class CoverPageDelegate(view: ReadView) : LinearPageDelegate(view)
class SlidePageDelegate(view: ReadView) : LinearPageDelegate(view)

abstract class LinearPageDelegate(view: ReadView) : HorizontalPageDelegate(view) {
    // ReaderSurface forwards the current gesture to the Flutter painter before each frame.
    override fun onDraw(canvas: Canvas) = Unit

    override fun onAnimStop() {
        if (!isCancel) readView.fillPage(mDirection)
    }
}
