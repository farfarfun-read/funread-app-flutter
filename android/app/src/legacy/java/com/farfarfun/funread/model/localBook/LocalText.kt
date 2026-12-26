package com.farfarfun.funread.model.localBook

import me.ag2s.umdlib.domain.UmdBook

private val padRegex = "^[\\n\\s]+".toRegex()

private const val blank: Byte = 0x0a
private const val maxLengthWithNoToc = 10 * 1024

internal fun textBody(text: String, title: String) = text.substringAfter(title).replace(padRegex, "　　")

internal fun installUmdDecoder(book: UmdBook) = Unit

internal fun fileCredits(stem: String): IntArray? = null

internal fun pdfPages(count: Int, chapter: Int, size: Int): IntArray? {
    val start = chapter.toLong() * size
    if (size <= 0 || start < 0L || start >= count) return null
    return intArrayOf(start.toInt(), minOf(count.toLong(), start + size).toInt())
}

internal fun textRuleHits(input: IntArray, used: Int, last: Int): IntArray {
    var end = last
    var hits = 0
    for (index in 0 until used step 2) {
        if (end == 0 || input[index] - end > 1000) {
            hits++
            end = input[index + 1]
        }
    }
    return intArrayOf(hits, end)
}

internal fun epubResources(count: Int, start: Int, next: Int, fragment: Boolean): IntArray {
    require(start in 0 until count && next in -1 until count)
    val end = when {
        next == -1 -> count
        next <= start -> start + 1
        fragment -> next + 1
        else -> next
    }
    return intArrayOf(start, end)
}

internal fun validUmdDirectory(offsets: IntArray, count: Int, size: Int, end: Int): Boolean =
    end in 0..size && end % 2 == 0 &&
        (offsets.size == count || offsets.size == count + 1 && offsets.lastOrNull() == end) &&
        offsets.indices.all { i ->
            offsets[i] in 0..end && offsets[i] % 2 == 0 && (i == 0 || offsets[i] >= offsets[i - 1])
        }

internal fun documentLinks(ids: IntArray, mobi: Boolean): IntArray {
    val links = IntArray(ids.size * 2)
    for (index in ids.indices.reversed()) {
        val same = index < ids.lastIndex && kotlin.math.abs(ids[index]) == kotlin.math.abs(ids[index + 1])
        links[index * 2] = when {
            index == ids.lastIndex -> -1
            same && !mobi -> links[index * 2 + 2]
            else -> index + 1
        }
        links[index * 2 + 1] = if (mobi && ids[index] < 0 && same) 1 else 0
    }
    return links
}

internal fun textHeadingPlan(points: LongArray, end: Long, characters: Long, split: Boolean): LongArray {
    require(points.size % 4 == 0)
    val plan = LongArray(points.size / 4 * 5)
    for (i in points.indices step 4) {
        val offset = i / 4 * 5
        val start = points[i]
        val limit = points.getOrElse(i + 4) { end }
        val position = points[i + 1]
        val next = points.getOrElse(i + 5) { characters }
        val title = points[i + 2]
        require(start in 0L..limit && limit <= end && position in 0L..next && next <= characters &&
            title in 0L..(limit - start))
        val divide = split && limit - start > 100 * 1024 && start + title < limit
        plan[offset] = start
        plan[offset + 1] = limit
        plan[offset + 2] = next - position
        plan[offset + 3] = if (i + 4 < points.size && points[i + 3] == 1L && !divide) 1L else 0L
        plan[offset + 4] = if (divide) start + title else -1L
    }
    return plan
}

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
