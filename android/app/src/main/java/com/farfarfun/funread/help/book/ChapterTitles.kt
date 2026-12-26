package com.farfarfun.funread.help.book

import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.model.NativeCore

private val unicodeWords = Regex("\\w").matches("雪")

internal fun chapterTitle(title: String?, numbers: IntArray, index: Int) = checkNotNull(
    NativeCore.chapterTitle(
        title.orEmpty().toCharArray(), numbers, index,
        AppPattern.unicodeSpaces, AppPattern.unicodeDigits, unicodeWords
    )
)
