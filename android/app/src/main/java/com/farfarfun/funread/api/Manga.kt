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

internal fun mangaRows(sources: List<String>, volume: Boolean, hidden: Boolean) =
    checkNotNull(NativeCore.mangaRows(Array(sources.size) { sources[it].toCharArray() }, volume, hidden))

internal fun mangaFilter(ink: Boolean, gray: Boolean, threshold: Int) = NativeCore.mangaFilter(ink, gray, threshold)

internal fun mangaMotion(
    mode: MangaAuto, visible: Boolean, menu: Boolean, loading: Boolean, horizontal: Boolean,
    noAnimation: Boolean, noSnap: Boolean, speed: Int
): MangaMotion {
    val state = checkNotNull(NativeCore.mangaMotion(
        mode.ordinal, visible, menu, loading, horizontal, noAnimation, noSnap, speed
    ))
    return MangaMotion(MangaAuto.entries[state[0]], state[1] != 0, state[2] != 0, state[3])
}

internal fun mangaDownload(bytes: Long, total: Long, complete: Boolean) =
    NativeCore.mangaDownload(bytes, total, complete)

internal fun mangaTap(x: Float, y: Float, width: Int, height: Int, disabled: Boolean) =
    NativeCore.mangaTap(x, y, width, height, disabled)

internal fun mangaPan(scale: Float, half: Int, initialHalf: Int, offset: Float) =
    NativeCore.mangaPan(scale, half, initialHalf, offset)

internal fun mangaToggle(flags: Int, option: Int) = NativeCore.mangaToggle(flags, option)
