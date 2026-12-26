package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal fun numberBounds(key: String): IntRange? {
    val (min, max) = NativeCore.numberBounds(key) ?: return null
    return min..max
}

internal fun webServicePort(value: Int) = NativeCore.webServicePort(value)

internal fun readerSettingChange(key: String) = checkNotNull(NativeCore.readerSettingChange(key))
