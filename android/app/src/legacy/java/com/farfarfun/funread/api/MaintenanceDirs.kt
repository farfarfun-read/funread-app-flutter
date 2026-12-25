package com.farfarfun.funread.api

import com.farfarfun.funread.utils.FileUtils
import java.io.File

internal fun clearAppDirs(web: Boolean, first: File, second: File) {
    FileUtils.delete(first, !web)
    FileUtils.delete(second, true)
}
