package com.farfarfun.funread.ui.file

import com.farfarfun.funread.model.NativeCore

internal fun pickerActions(mode: Int) = checkNotNull(NativeCore.pickerActions(mode))
internal fun pickerTypes(extensions: Array<String>) = checkNotNull(NativeCore.pickerTypes(extensions))
