package com.farfarfun.funread.model.localBook

import me.ag2s.umdlib.domain.UmdBook

private val padRegex = "^[\\n\\s]+".toRegex()

private const val blank: Byte = 0x0a
private const val maxLengthWithNoToc = 10 * 1024

internal fun textBody(text: String, title: String) = text.substringAfter(title).replace(padRegex, "　　")

internal fun installUmdDecoder(book: UmdBook) = Unit

internal fun fileCredits(stem: String): IntArray? = null

internal fun chapterEnds(buffer: ByteArray, length: Int): IntArray {
    val ends = ArrayList<Int>()
    var start = 0
    while (length - start > maxLengthWithNoToc) {
        var end = start + maxLengthWithNoToc
        while (end < length && buffer[end] != blank) end++
        ends.add(end)
        start = end
    }
    return ends.toIntArray()
}
