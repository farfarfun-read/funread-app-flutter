package com.farfarfun.funread.ui.book.manga

import android.content.Context
import com.bumptech.glide.Glide
import com.farfarfun.funread.help.glide.progress.ProgressManager
import com.farfarfun.funread.model.BookCover
import com.farfarfun.funread.model.ReadManga
import com.farfarfun.funread.ui.book.manga.entities.MangaPage
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.runInterruptible

internal suspend fun Context.mangaImage(page: MangaPage, progress: (Int) -> Unit): ByteArray {
    val manager = Glide.with(this)
    val unsubscribe = ProgressManager.subscribe(page.mImageUrl) { _, percent, _, _ -> progress(percent) }
    try {
        // The same source-aware download as prefetch retains all animation frames.
        val request = BookCover.preloadManga(this, page.mImageUrl, sourceOrigin = ReadManga.book?.origin).submit()
        try {
            return runInterruptible(IO) { checkNotNull(request.get()).readBytes() }
        } finally {
            manager.clear(request)
        }
    } finally {
        unsubscribe()
    }
}
