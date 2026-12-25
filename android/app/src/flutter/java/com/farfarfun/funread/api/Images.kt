package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal fun imageSample(width: Int, height: Int, targetWidth: Int, targetHeight: Int) =
    NativeCore.imageSample(width, height, targetWidth, targetHeight)

internal fun thumbnailSample(width: Int, height: Int, side: Int, pixels: Int) =
    NativeCore.thumbnailSample(width, height, side, pixels)

internal fun imageCacheMb(value: Int) =
    NativeCore.imageCacheMb(value)

internal fun imageCapacity(limit: Int, used: Int, items: Int, incoming: Int) =
    NativeCore.imageCapacity(limit, used, items, incoming)

internal fun paperColor(samples: IntArray) = NativeCore.paperColor(samples)
