package com.farfarfun.funread.help.book

object ContentHelp {
    fun reSegment(content: String, chapterName: String) =
        OriginalContentHelp.legacySegment(content, chapterName, Math::random)
}

internal fun duplicateTitleEnd(text: String, book: String, title: String, flexible: Boolean): Int {
    return platformTitleEnd(text, book, title, flexible)
}

internal fun normalizeRuleLines(text: String) = text.lines().joinToString("\n") { it.trim() }

internal fun contentParagraphs(text: String, includeTitle: Boolean, indent: String): ArrayList<String> {
    val contents = arrayListOf<String>()
    for (line in text.split("\n")) {
        val paragraph = line.trim { it.code <= 0x20 || it == '　' }
        if (paragraph.isNotEmpty()) {
            contents.add(if (contents.isEmpty() && includeTitle) paragraph else indent + paragraph)
        }
    }
    return contents
}
