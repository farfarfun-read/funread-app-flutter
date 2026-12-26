package com.farfarfun.funread.help.book

import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.AppPattern.unicodeSpaces
import com.farfarfun.funread.model.NativeCore

object ContentHelp {
    fun reSegment(content: String, chapterName: String): String {
        val text = NativeCore.reflow(content.toCharArray(), chapterName.toCharArray(), unicodeSpaces, null)
        if (text != null) return text.concatToString()
        AppLog.put("重新分段失败，保留原文")
        return content
    }
}

internal fun duplicateTitleEnd(text: String, book: String, title: String, flexible: Boolean): Int {
    val end = NativeCore.titleEnd(
        text.toCharArray(), book.toCharArray(), title.toCharArray(), flexible, unicodeSpaces
    )
    // The Android pattern resolves ambiguous punctuation and device-specific Unicode classes.
    return if (end == -2) platformTitleEnd(text, book, title, flexible) else end
}

internal fun normalizeRuleLines(text: String): String {
    val offsets = checkNotNull(NativeCore.contentRanges(text.toCharArray(), true))
    return buildString(text.length) {
        for (i in offsets.indices step 2) {
            if (i > 0) append('\n')
            append(text, offsets[i], offsets[i + 1])
        }
    }
}

internal fun contentParagraphs(text: String, includeTitle: Boolean, indent: String): ArrayList<String> {
    val offsets = checkNotNull(NativeCore.contentRanges(text.toCharArray(), false))
    val contents = ArrayList<String>(offsets.size / 2)
    for (i in offsets.indices step 2) {
        val paragraph = text.substring(offsets[i], offsets[i + 1])
        contents.add(if (i == 0 && includeTitle) paragraph else indent + paragraph)
    }
    return contents
}
