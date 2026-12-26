package com.farfarfun.funread.ui.book.read.page.delegate

import com.farfarfun.funread.ui.book.read.page.ReadView

class CoverPageDelegate(view: ReadView) : LinearPageDelegate(view)
class SlidePageDelegate(view: ReadView) : LinearPageDelegate(view)

abstract class LinearPageDelegate(view: ReadView) : HorizontalPageDelegate(view) {
    override fun onAnimStop() {
        if (!isCancel) readView.fillPage(mDirection)
    }
}
