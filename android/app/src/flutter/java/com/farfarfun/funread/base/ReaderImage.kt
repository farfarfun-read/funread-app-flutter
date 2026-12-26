package com.farfarfun.funread.base

import android.content.Context
import com.farfarfun.funread.data.entities.SearchBook
import io.flutter.plugin.common.MethodCall
import android.graphics.Bitmap
import androidx.appcompat.content.res.AppCompatResources
import androidx.core.graphics.drawable.toBitmap
import com.bumptech.glide.Glide
import com.bumptech.glide.load.resource.gif.GifDrawable
import com.farfarfun.funread.model.BookCover
import com.farfarfun.funread.help.config.AppConfig
import com.bumptech.glide.request.RequestOptions
import com.farfarfun.funread.help.glide.ImageLoader
import com.farfarfun.funread.help.glide.OkHttpModelLoader
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.withContext
import kotlinx.coroutines.runInterruptible
import java.io.ByteArrayOutputStream

internal suspend fun Context.readerImage(
    origin: String, path: String?, width: Int, height: Int, wifiOnly: Boolean = false, fitCenter: Boolean = false
): ByteArray = withContext(IO) {
    val scale = resources.displayMetrics.density
    val request = ImageLoader.load(applicationContext, path)
        .apply(RequestOptions().disallowHardwareConfig().set(OkHttpModelLoader.sourceOriginOption, origin)
            .set(OkHttpModelLoader.loadOnlyWifiOption, wifiOnly))
    val future = (if (fitCenter) request.fitCenter() else request.centerCrop())
        .submit((width * scale).toInt(), (height * scale).toInt())
    try {
        val drawable = runInterruptible { future.get() }
        if (drawable is GifDrawable) {
            // Copy the source before releasing Glide's drawable. Flutter decodes all frames.
            val data = drawable.buffer.duplicate()
            data.rewind()
            return@withContext ByteArray(data.remaining()).also { data.get(it) }
        }
        val bytes = ByteArrayOutputStream()
        check(drawable.toBitmap().compress(Bitmap.CompressFormat.PNG, 100, bytes))
        bytes.toByteArray()
    } finally {
        Glide.with(applicationContext).clear(future)
    }
}

internal fun Context.drawableBytes(id: Int): ByteArray {
    val icon = requireNotNull(AppCompatResources.getDrawable(this, id))
    val output = ByteArrayOutputStream()
    icon.toBitmap().compress(Bitmap.CompressFormat.PNG, 100, output)
    return output.toByteArray()
}

internal suspend fun Context.defaultCoverBytes(width: Int): ByteArray = withContext(IO) {
    val drawable = BookCover.defaultDrawable
    val scale = minOf(1f, width * resources.displayMetrics.density / drawable.intrinsicWidth)
    val bitmap = drawable.toBitmap(
        (drawable.intrinsicWidth * scale).toInt().coerceAtLeast(1),
        (drawable.intrinsicHeight * scale).toInt().coerceAtLeast(1)
    )
    ByteArrayOutputStream().use {
        check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, it))
        it.toByteArray()
    }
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
