package com.farfarfun.funread.ui.book.manga

import android.content.Context
import android.graphics.Bitmap
import androidx.core.graphics.drawable.toBitmap
import com.bumptech.glide.Glide
import com.bumptech.glide.request.RequestOptions
import com.bumptech.glide.load.resource.gif.GifDrawable
import com.farfarfun.funread.help.glide.progress.ProgressManager
import com.farfarfun.funread.model.BookCover
import com.farfarfun.funread.model.ReadManga
import com.farfarfun.funread.ui.book.manga.entities.EpaperTransformation
import com.farfarfun.funread.ui.book.manga.entities.GrayscaleTransformation
import com.farfarfun.funread.ui.book.manga.entities.MangaPage
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.runInterruptible
import java.io.ByteArrayOutputStream

internal suspend fun Context.mangaImage(
    page: MangaPage, filter: Int, progress: (Int) -> Unit
): ByteArray {
    val transform = when (filter) {
        -2 -> GrayscaleTransformation()
        -1 -> null
        else -> EpaperTransformation(filter)
    }
    val manager = Glide.with(this)
    val unsubscribe = ProgressManager.subscribe(page.mImageUrl) { _, percent, _, _ -> progress(percent) }
    try {
        val request = BookCover.loadManga(this, page.mImageUrl,
            sourceOrigin = ReadManga.book?.origin, transformation = transform)
            .apply(RequestOptions().disallowHardwareConfig()).submit()
        try {
            return runInterruptible(IO) {
                val image = request.get()
                if (image is GifDrawable && transform == null) {
                    val buffer = image.buffer
                    ByteArray(buffer.remaining()).also { buffer.get(it) }
                } else {
                    val bytes = ByteArrayOutputStream()
                    check(image.toBitmap().compress(Bitmap.CompressFormat.PNG, 100, bytes))
                    bytes.toByteArray()
                }
            }
        } finally {
            manager.clear(request)
        }
    } finally {
        unsubscribe()
    }
}
