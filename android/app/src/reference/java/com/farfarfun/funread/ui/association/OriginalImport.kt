package com.farfarfun.funread.ui.association

internal fun legacyImportRoute(path: String?, host: String?): String = when (path) {
    "/bookSource" -> "bookSource"
    "/rssSource" -> "rssSource"
    "/replaceRule" -> "replaceRule"
    "/textTocRule" -> "txtRule"
    "/httpTTS" -> "httpTts"
    "/dictRule" -> "dictRule"
    "/theme" -> "theme"
    "/readConfig" -> "readConfig"
    "/addToBookshelf" -> "addToBookshelf"
    "/importonline" -> when (host) {
        "booksource" -> "bookSource"
        "rsssource" -> "rssSource"
        "replace" -> "replaceRule"
        else -> "detect"
    }
    else -> "detect"
}

internal fun legacyImportKind(keys: Set<String>): String = when {
    "bookSourceUrl" in keys -> "bookSource"
    "sourceUrl" in keys -> "rssSource"
    "pattern" in keys -> "replaceRule"
    "themeName" in keys -> "theme"
    "showRule" in keys -> "dictRule"
    "name" in keys && "rule" in keys -> "txtRule"
    "name" in keys && "url" in keys -> "httpTts"
    else -> ""
}
