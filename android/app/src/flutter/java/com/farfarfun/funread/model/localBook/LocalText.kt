package com.farfarfun.funread.model.localBook

import me.ag2s.umdlib.domain.UmdBook
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.model.NativeCore

internal fun chapterEnds(buffer: ByteArray, length: Int) =
    checkNotNull(NativeCore.textChapterEnds(buffer, length))

internal fun textBody(text: String, title: String) = checkNotNull(
    NativeCore.textBody(text.toCharArray(), title.toCharArray(), AppPattern.unicodeSpaces)
).concatToString()

internal fun installUmdDecoder(book: UmdBook) {
    book.chapters.setTextDecoder { bytes, start, end, body ->
        NativeCore.umdText(bytes, start, end, body)?.concatToString()
    }
}

internal fun fileCredits(stem: String) = NativeCore.fileCredits(stem.toCharArray())
