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

internal fun mangaRows(sources: List<String>, volume: Boolean, hidden: Boolean): IntArray {
    val indices = sources.indices.filter { it == 0 || sources[it] != sources[it - 1] }
    val header = when {
        indices.isEmpty() && volume -> 2
        indices.isNotEmpty() && hidden -> 0
        else -> 1
    }
    return (listOf(header) + indices).toIntArray()
}

internal fun mangaFilter(ink: Boolean, gray: Boolean, threshold: Int) = when {
    gray -> -2
    ink -> threshold.coerceIn(0, 255)
    else -> -1
}

internal fun mangaMotion(
    mode: MangaAuto, visible: Boolean, menu: Boolean, loading: Boolean, horizontal: Boolean,
    noAnimation: Boolean, noSnap: Boolean, speed: Int
): MangaMotion {
    val option = horizontal && !noAnimation
    val running = if (visible && !menu && !loading) mode else MangaAuto.Off
    val value = speed.coerceIn(1, 9999)
    val millis = when (running) {
        MangaAuto.Off -> 0
        MangaAuto.Page -> value * 1000
        MangaAuto.Scroll -> kotlin.math.ceil(16f / value * 10000).toInt()
    }
    return MangaMotion(running, option, option && !noSnap && mode != MangaAuto.Scroll, millis)
}

internal fun mangaDownload(bytes: Long, total: Long, complete: Boolean) = when {
    complete -> 100
    total == -1L -> 0
    else -> (bytes * 1f / total * 100f).toInt().coerceIn(0, 100)
}

internal fun mangaTap(x: Float, y: Float, width: Int, height: Int, disabled: Boolean) = when {
    x >= width * .33f && x < width * .66f && y >= height * .33f && y < height * .66f -> 0
    disabled || y < height * .66f || y >= height || !y.isFinite() -> -1
    x >= 0 && x < width * .33f -> 1
    x >= width * .66f && x < width -> 2
    else -> -1
}

internal fun mangaPan(scale: Float, half: Int, initialHalf: Int, offset: Float): Float {
    if (scale < 1) return (initialHalf - half).toFloat()
    val limit = half * (scale - 1)
    return offset.coerceIn(-limit, limit)
}

internal fun mangaToggle(flags: Int, option: Int): Int {
    val selected = MangaOption.entries.getOrNull(option) ?: return flags
    val cleared = when (selected) {
        MangaOption.Page -> MangaOption.Scroll
        MangaOption.Scroll -> MangaOption.Page
        MangaOption.Ink -> MangaOption.Gray
        MangaOption.Gray -> MangaOption.Ink
        else -> null
    }
    return (flags xor selected.mask) and (cleared?.mask ?: 0).inv()
}
