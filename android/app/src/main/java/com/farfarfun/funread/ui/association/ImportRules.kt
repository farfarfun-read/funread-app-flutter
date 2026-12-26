package com.farfarfun.funread.ui.association

import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.model.NativeCore

internal fun historyAction(value: String, known: Boolean, remove: Boolean) =
    NativeCore.historyAction(value.toCharArray(), known, remove)

internal fun shareHasLink(text: String) = NativeCore.shareHasLink(text.toCharArray(), AppPattern.unicodeSpaces)
