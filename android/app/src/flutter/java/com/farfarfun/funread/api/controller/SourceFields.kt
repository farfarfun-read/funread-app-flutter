package com.farfarfun.funread.api.controller

import com.farfarfun.funread.data.entities.BaseSource
import com.farfarfun.funread.model.NativeCore

internal fun BaseSource.hasSaveFields(batch: Boolean): Boolean {
    val name: String? = getTag()
    val url: String? = getKey()
    // Gson can populate a non-null property with JSON null.
    if (name == null || url == null) return batch && name!!.isNotBlank() && url!!.isNotBlank()
    return NativeCore.sourceFields(name.toCharArray(), url.toCharArray(), batch)
}
