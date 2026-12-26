package com.farfarfun.funread.base

import android.content.Context
import com.farfarfun.funread.data.entities.SearchBook
import io.flutter.plugin.common.MethodCall
import com.farfarfun.funread.api.Artwork
import android.graphics.Bitmap
import androidx.appcompat.content.res.AppCompatResources
import androidx.core.graphics.drawable.toBitmap
import com.farfarfun.funread.model.BookCover
import com.farfarfun.funread.help.config.AppConfig
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream

internal suspend fun Context.readerImage(
    origin: String, path: String?, width: Int, height: Int, wifiOnly: Boolean = false, fitCenter: Boolean = false
): ByteArray = withContext(IO) {
    val scale = resources.displayMetrics.density
    val data = Artwork.bytes(path, origin, wifiOnly)
    if (data.isGif()) data else Artwork.bitmap(data, (width * scale).toInt(), (height * scale).toInt(), fitCenter).png()
}

internal fun ByteArray.isGif() = size >= 6 && (decodeToString(0, 6) == "GIF87a" || decodeToString(0, 6) == "GIF89a")

internal fun Bitmap.png(): ByteArray = ByteArrayOutputStream().use {
    check(compress(Bitmap.CompressFormat.PNG, 100, it))
    it.toByteArray()
}

internal fun Context.drawableBytes(id: Int, sizeDp: Int? = null): ByteArray {
    val icon = requireNotNull(AppCompatResources.getDrawable(this, id))
    val px = sizeDp?.let { (it * resources.displayMetrics.density + 0.5f).toInt() }
    val bitmap = if (px == null) icon.toBitmap() else icon.toBitmap(px, px)
    return bitmap.png()
}

internal suspend fun Context.defaultCoverBytes(width: Int): ByteArray = withContext(IO) {
    val drawable = BookCover.defaultDrawable
    val scale = minOf(1f, width * resources.displayMetrics.density / drawable.intrinsicWidth)
    val bitmap = drawable.toBitmap(
        (drawable.intrinsicWidth * scale).toInt().coerceAtLeast(1),
        (drawable.intrinsicHeight * scale).toInt().coerceAtLeast(1)
    )
    bitmap.png()
}

internal suspend fun Context.coverSettings(width: Int) = mapOf(
    "image" to defaultCoverBytes(width),
    "defaultOnly" to AppConfig.useDefaultCover,
    "drawName" to BookCover.drawBookName,
    "drawAuthor" to BookCover.drawBookAuthor
)

internal suspend fun Context.resultCover(
    call: MethodCall, books: List<SearchBook>, width: Int, wifiOnly: Boolean
): ByteArray? {
    if (AppConfig.useDefaultCover) return null
    val key = call.argument<String>("key") ?: return null
    val origin = call.argument<String>("origin") ?: return null
    val path = call.argument<String>("cover") ?: return null
    if (path.isEmpty() || path == "use_default_cover") return null
    val book = books.firstOrNull { it.bookUrl == key && it.origin == origin && it.coverUrl == path } ?: return null
    return readerImage(book.origin, path, width, width * 7 / 5, wifiOnly && AppConfig.loadCoverOnlyWifi)
}
