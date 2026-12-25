package com.farfarfun.funread.ui.rss.read

import com.farfarfun.funread.model.NativeCore

internal object RssHtml {
    fun render(content: String, style: String?) =
        checkNotNull(NativeCore.rssHtml(content.toCharArray(), style.orEmpty().toCharArray())).concatToString()
}
