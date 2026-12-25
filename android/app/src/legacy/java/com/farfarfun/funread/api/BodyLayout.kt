package com.farfarfun.funread.api

internal fun bodyParts(text: String, single: Boolean, pending: Boolean) =
    platformBodyParts(text, single, pending)

internal fun imageRanges(text: String): IntArray {
    val ranges = ArrayList<Int>()
    val matcher = imgPattern.matcher(text)
    while (matcher.find()) {
        ranges.add(matcher.start())
        ranges.add(matcher.end())
        ranges.add(matcher.start(1))
        ranges.add(matcher.end(1))
    }
    return ranges.toIntArray()
}
