package com.farfarfun.funread.api

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.ImageProvider
import com.farfarfun.funread.utils.putPrefInt

internal fun numberSetting(key: String) = with(AppConfig) {
    when (key) {
        PreferKey.preDownloadNum -> preDownloadNum
        PreferKey.pageTouchSlop -> pageTouchSlop
        PreferKey.threadCount -> threadCount
        PreferKey.webPort -> webPort
        PreferKey.bitmapCacheSize -> bitmapCacheSize
        PreferKey.imageRetainNum -> imageRetainNum
        PreferKey.sourceEditMaxLine -> sourceEditMaxLine
        else -> error("Unknown numeric preference")
    }
}

internal fun saveNumberSetting(key: String, value: Int) {
    require(value in requireNotNull(numberBounds(key)))
    appCtx.putPrefInt(key, value)
    if (key == PreferKey.bitmapCacheSize) ImageProvider.bitmapLruCache.resize(ImageProvider.cacheSize)
}
