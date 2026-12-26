package com.farfarfun.funread.utils

import com.farfarfun.funread.model.NativeCore

internal val foldLongS by lazy { Regex("(?i)s").matches("ſ") }

internal fun String.ruleFlag(nullIsTrue: Boolean) = NativeCore.ruleFlag(toCharArray(), nullIsTrue, foldLongS)
