package com.farfarfun.funread.api

import com.farfarfun.funread.ui.book.manga.config.MangaFooterConfig
import com.farfarfun.funread.ui.book.manga.entities.MangaPage

internal fun MangaPage.mangaFooter(
    config: MangaFooterConfig, page: String, chapter: String, progress: String, ratio: String
): String = with(config) {
    buildString {
        if (!hideChapterName) append(mChapterName).append(' ')
        if (!hidePageNumber) {
            if (!hidePageNumberLabel) append(page)
            append("${index + 1}/$imageCount ")
        }
        if (!hideChapter) {
            if (!hideChapterLabel) append(chapter)
            append("${chapterIndex + 1}/$chapterSize ")
        }
        if (!hideProgressRatio) {
            if (!hideProgressRatioLabel) append(progress)
            append(ratio)
        }
    }
}

internal fun mangaPosition(previous: Int, index: Int, count: Int, hidden: Boolean): IntArray {
    val page = if (count > 0) index.coerceIn(0, count - 1) else 0
    val offset = if (!hidden && count > 0) 1 else 0
    return intArrayOf(page, previous + page + offset)
}

internal fun mangaMatrix(r: Int, g: Int, b: Int, a: Int): FloatArray {
    require(r in 0..255 && g in 0..255 && b in 0..255 && a in 0..255) {
        "ARGB values must be between 0-255"
    }
    return floatArrayOf(
        (255 - r) / 255f, 0f, 0f, 0f, 0f,
        0f, (255 - g) / 255f, 0f, 0f, 0f,
        0f, 0f, (255 - b) / 255f, 0f, 0f,
        0f, 0f, 0f, (255 - a) / 255f, 0f
    )
}

internal fun mangaInk(pixels: IntArray, threshold: Int) {
    for (i in pixels.indices) {
        pixels[i] = if (android.graphics.Color.red(pixels[i]) < threshold) -0x1000000 else -1
    }
}

internal fun mangaLoad(current: Int, index: Int, volume: Boolean, length: Int, images: Int): MangaLoad {
    val offset = index.toLong() - current
    if (offset !in -1L..1L) return MangaLoad.Ignore
    if (length < 0) return if (offset == 0L) MangaLoad.Failed else MangaLoad.Ignore
    if (!volume && length == 0) return if (offset == 0L) MangaLoad.Empty else MangaLoad.Ignore
    if (!volume && images == 0) return if (offset == 0L) MangaLoad.NoImages else MangaLoad.Ignore
    return when (offset) {
        -1L -> MangaLoad.Previous
        1L -> MangaLoad.Next
        else -> MangaLoad.Current
    }
}
