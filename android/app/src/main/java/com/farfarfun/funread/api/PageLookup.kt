package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal fun lookupPagePosition(starts: IntArray, pos: Int, direction: Int, lastEnd: Int): Int {
    val result = NativeCore.pageLookup(starts, pos, direction, lastEnd)
    return if (result == Int.MIN_VALUE) -1 else result
}

internal fun aloudSpan(lengths: IntArray, position: Int) =
    checkNotNull(NativeCore.aloudSpan(lengths, position))

internal fun columnPosition(parts: IntArray) =
    NativeCore.columnPosition(parts).also { check(it != Int.MIN_VALUE) }

internal fun bottomOffsets(count: Int, top: Float, bottom: Float, step: Float, height: Int, edge: Int) =
    checkNotNull(NativeCore.bottomOffsets(count, top, bottom, step, height, edge))

internal fun searchPositions(text: String, query: String, occurrence: Int, layout: IntArray): IntArray? = NativeCore.searchPositions(text.toCharArray(), query.toCharArray(), occurrence, layout)

internal fun linePositions(start: Int, length: Int, paragraph: Int, offsets: IntArray) =
    checkNotNull(NativeCore.linePositions(start, length, paragraph, offsets))
