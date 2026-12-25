package com.farfarfun.funread.api

import com.farfarfun.funread.data.entities.BaseSource
import com.farfarfun.funread.utils.isAbsUrl
import com.farfarfun.funread.utils.isJsonArray
import com.farfarfun.funread.utils.isJsonObject

internal fun BaseSource.hasSaveFields(batch: Boolean): Boolean {
    val name: String? = getTag()
    val url: String? = getKey()
    // Gson can populate a non-null property with JSON null.
    return if (batch) name!!.isNotBlank() && url!!.isNotBlank()
    else !name.isNullOrEmpty() && !url.isNullOrEmpty()
}

internal fun editorInput(kind: EditorKind, text: String): EditorInput {
    val book = kind == EditorKind.Book
    val old = book && (text.contains("ruleSearchUrl") || text.contains("ruleFindUrl"))
    return when {
        book && text.isAbsUrl() -> EditorInput.Url
        text.isJsonObject() -> if (old) EditorInput.OldObject else EditorInput.Object
        kind != EditorKind.Rss && text.isJsonArray() -> if (old) EditorInput.OldArray else EditorInput.Array
        else -> EditorInput.Invalid
    }
}
