package com.farfarfun.funread.api

import com.farfarfun.funread.help.config.AppConfig

internal fun mainPages(): IntArray {
    val pages = mutableListOf(0)
    if (AppConfig.showDiscovery) pages.add(1)
    if (AppConfig.showRSS) pages.add(2)
    pages.add(3)
    val home = listOf("bookshelf", "explore", "rss", "my").indexOf(AppConfig.defaultHomePage)
    return intArrayOf(pages.indexOf(home).coerceAtLeast(0)) + pages.toIntArray()
}
