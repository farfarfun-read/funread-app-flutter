package com.farfarfun.funread.api.controller

import com.farfarfun.funread.data.entities.BaseSource

internal fun BaseSource.hasSaveFields(batch: Boolean): Boolean {
    val name: String? = getTag()
    val url: String? = getKey()
    // Gson can populate a non-null property with JSON null.
    return if (batch) name!!.isNotBlank() && url!!.isNotBlank()
    else !name.isNullOrEmpty() && !url.isNullOrEmpty()
}
