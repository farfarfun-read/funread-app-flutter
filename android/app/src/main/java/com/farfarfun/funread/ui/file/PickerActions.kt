package com.farfarfun.funread.ui.file

internal fun typesOfExtensions(extensions: Array<String>?, lookup: (String) -> String?): Array<String> {
    if (extensions.isNullOrEmpty()) return arrayOf("*/*")
    val flags = pickerTypes(extensions)
    val types = hashSetOf<String>()
    extensions.forEachIndexed { i, ext ->
        val type = flags[i].toInt()
        types.add(when (type) {
            1 -> "*/*"
            2 -> "text/*"
            else -> lookup(ext) ?: "application/octet-stream"
        })
    }
    return types.toTypedArray()
}
