package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore
import java.io.File

internal fun clearAppDirs(web: Boolean, first: File, second: File) {
    check(NativeCore.clearAppDataDirs(web, first.absolutePath, second.absolutePath))
}
