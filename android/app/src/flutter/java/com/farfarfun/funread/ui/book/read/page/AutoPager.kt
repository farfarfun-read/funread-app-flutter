package com.farfarfun.funread.ui.book.read.page

typealias AutoPager = AutoPageClock

internal fun ReadView.preparePages() {
    // ReaderSurface collects visible pages on the next pre-draw, including updated images.
    postInvalidateOnAnimation()
}
