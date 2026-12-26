package com.farfarfun.funread.api

import java.util.regex.Pattern

internal val imgPattern: Pattern = Pattern.compile("<img[^>]*src=['\"]([^'\"]*(?:['\"][^>]+\\})?)['\"][^>]*>")

internal fun platformBodyParts(text: String, single: Boolean, pending: Boolean): IntArray {
    val parts = arrayListOf(0)
    fun append(kind: BodyPart, start: Int = 0, end: Int = 0) {
        parts.add(kind.ordinal)
        parts.add(start)
        parts.add(end)
    }
    if (single && pending) append(BodyPart.BREAK)
    val matcher = imgPattern.matcher(text)
    var start = 0
    while (matcher.find()) {
        if (text.substring(start, matcher.start()).isNotBlank()) {
            append(BodyPart.TEXT, start, matcher.start())
        }
        append(BodyPart.IMAGE, matcher.start(1), matcher.end(1))
        start = matcher.end()
    }
    if (start < text.length) {
        if (single && start > 0) append(BodyPart.BREAK)
        if (text.substring(start).isNotBlank()) append(BodyPart.TEXT, start, text.length)
    } else if (single && start > 0) {
        parts[0] = 1
    }
    return parts.toIntArray()
}
