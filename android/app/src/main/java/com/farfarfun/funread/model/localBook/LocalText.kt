package com.farfarfun.funread.model.localBook

import me.ag2s.umdlib.domain.UmdBook
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.model.NativeCore

internal fun chapterEnds(buffer: ByteArray, length: Int) =
    checkNotNull(NativeCore.textChapterEnds(buffer, length))

internal fun textHeadingPlan(points: LongArray, end: Long, characters: Long, split: Boolean) =
    checkNotNull(NativeCore.textHeadingPlan(points, end, characters, split)) { "无效的章节范围" }

internal fun textBody(text: String, title: String) = checkNotNull(
    NativeCore.textBody(text.toCharArray(), title.toCharArray(), AppPattern.unicodeSpaces)
).concatToString()

internal fun installUmdDecoder(book: UmdBook) {
    book.chapters.setTextDecoder { bytes, start, end, body ->
        NativeCore.umdText(bytes, start, end, body)?.concatToString()
    }
}

internal fun fileCredits(stem: String): Pair<String, String>? {
    val fields = checkNotNull(NativeCore.fileCredits(stem.toCharArray(), AppPattern.extraBreaks))
    if (fields.isEmpty()) return null
    val credit = stem.substring(fields[0], fields[1]) + stem.substring(fields[4], fields[5])
    return stem.substring(fields[2], fields[3]) to credit
}

internal fun pdfPages(count: Int, chapter: Int, size: Int) = NativeCore.pdfPages(count, chapter, size)

internal fun epubResources(count: Int, start: Int, next: Int, fragment: Boolean) =
    checkNotNull(NativeCore.epubResources(count, start, next, fragment))

internal fun validUmdDirectory(offsets: IntArray, count: Int, size: Int, end: Int) =
    NativeCore.validUmdDirectory(offsets, count, size, end)

internal fun documentLinks(ids: IntArray, mobi: Boolean) = checkNotNull(NativeCore.documentLinks(ids, mobi))

internal fun textRuleHits(input: IntArray, used: Int, last: Int) =
    checkNotNull(NativeCore.textRuleHits(input, used, last))
