package com.farfarfun.funread.ui.rss.read

internal object RssHtml {
    fun render(content: String, style: String?) = ReferenceRssHtml.legacy(content, style)
}
