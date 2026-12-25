package com.farfarfun.funread.data.entities

import com.farfarfun.funread.model.NativeCore

internal fun variableCommentText(comment: String?, hint: String): String {
    if (comment == null) return hint
    return checkNotNull(NativeCore.variableComment(comment.toCharArray(), hint.toCharArray())).concatToString()
}
