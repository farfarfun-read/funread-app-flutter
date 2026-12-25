package com.farfarfun.funread.ui.file

internal fun pickerActions(mode: Int): IntArray {
    return when (mode) {
        HandleFileContract.DIR -> intArrayOf(0, 10, 112)
        HandleFileContract.FILE -> intArrayOf(1, 11)
        HandleFileContract.DIR_SYS -> intArrayOf(0, 112)
        HandleFileContract.EXPORT -> intArrayOf(111, 0, 10, 112)
        HandleFileContract.IMAGE -> intArrayOf(4, 1, 11)
        else -> intArrayOf()
    }
}

internal fun pickerTypes(extensions: Array<String>) = ByteArray(extensions.size) {
    when (extensions[it]) {
        "*" -> 1
        "txt", "xml" -> 2
        else -> 0
    }
}
