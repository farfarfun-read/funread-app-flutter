package com.farfarfun.funread.api

import android.content.Context
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.help.book.BookHelp
import splitties.init.appCtx
import java.io.File
import java.util.concurrent.TimeUnit

internal object MaintenanceApi {
    fun expireRecords(clearSearch: Boolean) {
        val now = System.currentTimeMillis()
        appDb.cacheDao.clearDeadline(now)
        if (clearSearch) appDb.searchBookDao.clearExpired(now - TimeUnit.DAYS.toMillis(1))
        SourceRegistry.adjustSortNumber()
    }

    fun clearCache() = clearAppDirs(false, File(BookHelp.cachePath), appCtx.cacheDir)

    fun clearWebViewData() = clearAppDirs(
        true, appCtx.getDir("webview", Context.MODE_PRIVATE),
        appCtx.getDir("hws_webview", Context.MODE_PRIVATE)
    )

    fun shrinkDatabase() = appDb.openHelper.writableDatabase.execSQL("VACUUM")
}
