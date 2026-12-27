package com.farfarfun.funread.api

internal fun autoPageStep(motion: DoubleArray, height: Int, seconds: Int, elapsed: Long, scroll: Boolean): Boolean =
    RowReference.autoPageStep(motion, height, seconds, elapsed, scroll)
