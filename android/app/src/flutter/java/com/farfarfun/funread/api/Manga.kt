package com.farfarfun.funread.api

import com.farfarfun.funread.ui.book.manga.config.MangaFooterConfig
import com.farfarfun.funread.ui.book.manga.entities.MangaPage
import com.farfarfun.funread.model.NativeCore

internal fun MangaPage.mangaFooter(
    config: MangaFooterConfig, page: String, chapter: String, progress: String, ratio: String
): String = with(config) {
    val hidden = booleanArrayOf(hideChapterName, hidePageNumber, hidePageNumberLabel,
        hideChapter, hideChapterLabel, hideProgressRatio, hideProgressRatioLabel)
    checkNotNull(NativeCore.mangaFooter(
        hidden, mChapterName.toCharArray(), page.toCharArray(), chapter.toCharArray(),
        progress.toCharArray(), ratio.toCharArray(), index, imageCount, chapterIndex, chapterSize
    )).concatToString()
}

internal fun mangaPosition(previous: Int, index: Int, count: Int, hidden: Boolean) =
    checkNotNull(NativeCore.mangaPosition(previous, index, count, hidden))

internal fun mangaMatrix(r: Int, g: Int, b: Int, a: Int) =
    requireNotNull(NativeCore.mangaMatrix(r, g, b, a)) { "ARGB values must be between 0-255" }

internal fun mangaInk(pixels: IntArray, threshold: Int) {
    check(NativeCore.mangaInk(pixels, threshold))
}

internal fun mangaLoad(current: Int, index: Int, volume: Boolean, length: Int, images: Int) =
    MangaLoad.entries[NativeCore.mangaLoad(current, index, volume, length, images)]
