package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal fun bodyParts(text: String, single: Boolean, pending: Boolean) =
    checkNotNull(NativeCore.bodyParts(text.toCharArray(), single, pending))

internal fun imageRanges(text: String) = checkNotNull(NativeCore.imageRanges(text.toCharArray()))
