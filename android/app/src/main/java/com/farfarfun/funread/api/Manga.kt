package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal fun mangaPosition(previous: Int, index: Int, count: Int, hidden: Boolean) =
    checkNotNull(NativeCore.mangaPosition(previous, index, count, hidden))

internal fun mangaInk(pixels: IntArray, threshold: Int) {
    check(NativeCore.mangaInk(pixels, threshold))
}

internal fun mangaLoad(current: Int, index: Int, volume: Boolean, length: Int, images: Int) =
    MangaLoad.entries[NativeCore.mangaLoad(current, index, volume, length, images)]

internal fun mangaRows(sources: List<String>, volume: Boolean, hidden: Boolean) =
    checkNotNull(NativeCore.mangaRows(Array(sources.size) { sources[it].toCharArray() }, volume, hidden))

internal fun mangaDownload(bytes: Long, total: Long, complete: Boolean) =
    NativeCore.mangaDownload(bytes, total, complete)

internal fun mangaToggle(flags: Int, option: Int) = NativeCore.mangaToggle(flags, option)
