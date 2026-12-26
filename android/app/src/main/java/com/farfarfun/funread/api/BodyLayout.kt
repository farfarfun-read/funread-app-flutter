package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal fun imageRanges(text: String) = checkNotNull(NativeCore.imageRanges(text.toCharArray()))
