package com.farfarfun.funread.ui.file

import com.farfarfun.funread.model.NativeCore

internal fun pickerActions(mode: Int): IntArray {
    if (NativeCore.available) NativeCore.pickerActions(mode)?.let { return it }
    return when (mode) {
        HandleFileContract.DIR -> intArrayOf(0, 10, 112)
        HandleFileContract.FILE -> intArrayOf(1, 11)
        HandleFileContract.DIR_SYS -> intArrayOf(0, 112)
        HandleFileContract.EXPORT -> intArrayOf(111, 0, 10, 112)
        HandleFileContract.IMAGE -> intArrayOf(4, 1, 11)
        else -> intArrayOf()
    }
}

internal fun typesOfExtensions(extensions: Array<String>?, lookup: (String) -> String?): Array<String> {
    if (extensions.isNullOrEmpty()) return arrayOf("*/*")
    val flags = if (NativeCore.available) NativeCore.pickerTypes(extensions) else null
    val types = hashSetOf<String>()
    extensions.forEachIndexed { i, ext ->
        val type = flags?.get(i)?.toInt() ?: when (ext) {
            "*" -> 1
            "txt", "xml" -> 2
            else -> 0
        }
        types.add(when (type) {
            1 -> "*/*"
            2 -> "text/*"
            else -> lookup(ext) ?: "application/octet-stream"
        })
    }
    return types.toTypedArray()
}
