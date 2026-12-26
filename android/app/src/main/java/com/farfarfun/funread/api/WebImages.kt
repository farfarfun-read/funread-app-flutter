package com.farfarfun.funread.api

import com.farfarfun.funread.appCtx
import android.graphics.Bitmap
import android.graphics.drawable.Drawable
import androidx.core.graphics.drawable.toBitmap
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.model.BookCover
import com.farfarfun.funread.model.ImageProvider
import java.io.File
import java.util.WeakHashMap
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.withTimeoutOrNull

private val defaultCovers = WeakHashMap<Drawable, Bitmap>()

private fun allowedWebCover(path: String): Boolean {
    if (path.isBlank()) return false
    if (path.startsWith("http://", true) || path.startsWith("https://", true)) return true
    val target = runCatching { File(path).canonicalPath }.getOrNull() ?: return false
    val roots = listOfNotNull(
        appCtx.cacheDir, appCtx.externalCacheDir, appCtx.filesDir, appCtx.getExternalFilesDir(null)
    )
    if (roots.any { root ->
            runCatching { target.startsWith(root.canonicalPath + File.separator) }.getOrDefault(false)
        }) return true
    return appDb.bookDao.all.any { it.coverUrl == path || it.customCoverUrl == path }
}

private fun defaultWebCover(): Bitmap = synchronized(defaultCovers) {
    val drawable = BookCover.defaultDrawable
    defaultCovers.getOrPut(drawable) {
        Artwork.resize(drawable.toBitmap(), 84, 112)
    }
}

internal suspend fun webCover(path: String?): ReturnData {
    val safePath = path?.trim()?.takeIf(::allowedWebCover)
    val image = try {
        withTimeoutOrNull(3000) { safePath?.let { Artwork.bitmap(Artwork.bytes(it), 84, 112) } }
    } catch (e: CancellationException) {
        throw e
    } catch (_: Exception) {
        null
    }
    return try {
        ReturnData().setData(image ?: defaultWebCover())
    } catch (error: Exception) {
        ReturnData().setErrorMsg(error.localizedMessage ?: "getCover error")
    }
}

internal suspend fun webImage(url: String?, path: String?, width: Int?): ReturnData {
    if (url == null) return ReturnData().setErrorMsg("bookUrl为空")
    if (path == null) return ReturnData().setErrorMsg("图片链接为空")
    val book = editedBook(url) ?: return ReturnData().setErrorMsg("bookUrl不对")
    ImageProvider.cacheImage(book, path, editedBookSource(book.origin))
    return ReturnData().setData(ImageProvider.getImage(book, path, width?.coerceIn(1, 4096) ?: 640))
}
