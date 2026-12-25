package com.farfarfun.funread.api

import com.farfarfun.funread.constant.PreferKey

internal fun numberBounds(key: String) = when (key) {
    PreferKey.preDownloadNum, PreferKey.pageTouchSlop -> 0..9999
    PreferKey.threadCount -> 1..999
    PreferKey.webPort -> 1024..60000
    PreferKey.bitmapCacheSize -> 1..1024
    PreferKey.imageRetainNum -> 0..999
    PreferKey.sourceEditMaxLine -> 10..Int.MAX_VALUE
    else -> null
}

internal fun webServicePort(value: Int) = value.takeIf { it in 1024..65530 } ?: 1122
