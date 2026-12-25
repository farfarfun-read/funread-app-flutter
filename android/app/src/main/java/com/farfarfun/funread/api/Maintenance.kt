package com.farfarfun.funread.api

import android.content.Context
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.help.book.BookHelp
import splitties.init.appCtx
import java.io.File

internal object MaintenanceApi {
    fun clearCache() = clearAppDirs(false, File(BookHelp.cachePath), appCtx.cacheDir)

    fun clearWebViewData() = clearAppDirs(
        true, appCtx.getDir("webview", Context.MODE_PRIVATE),
        appCtx.getDir("hws_webview", Context.MODE_PRIVATE)
    )

    fun shrinkDatabase() = appDb.openHelper.writableDatabase.execSQL("VACUUM")
}
