package com.farfarfun.funread.data.entities

internal fun variableCommentText(comment: String?, hint: String) =
    if (comment.isNullOrBlank()) hint else "$comment\n$hint"
