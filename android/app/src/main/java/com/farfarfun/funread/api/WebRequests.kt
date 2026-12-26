package com.farfarfun.funread.api

import com.farfarfun.funread.web.webEndpoint

internal suspend fun webRead(path: String, query: Map<String, List<String>>): ReturnData? {
    fun field(name: String) = query[name]?.firstOrNull()
    return when (webEndpoint("GET", path)) {
        "getBookSource" -> WebSources.Book.get(field("url"))
        "getBookSources" -> WebSources.Book.all()
        "getBookshelf" -> webBookshelf()
        "getChapterList" -> webChapters(field("url"), refresh = false)
        "refreshToc" -> webChapters(field("url"), refresh = true)
        "getBookContent" -> webChapterContent(field("url"), field("index")?.toIntOrNull())
        "cover" -> webCover(field("path"))
        "image" -> webImage(field("url"), field("path"), field("width")?.toIntOrNull())
        "getReadConfig" -> webReadConfig()
        "getRssSource" -> WebSources.Rss.get(field("url"))
        "getRssSources" -> WebSources.Rss.all()
        "getReplaceRules" -> webReplacementRules()
        else -> null
    }
}

internal suspend fun webWrite(
    path: String,
    body: String?,
    parameters: Map<String, List<String>> = emptyMap(),
    files: Map<String, String> = emptyMap()
): ReturnData? {
    return when (webEndpoint("POST", path)) {
        "saveBookSource" -> WebSources.Book.save(body, batch = false)
        "saveBookSources" -> WebSources.Book.save(body, batch = true)
        "deleteBookSources" -> WebSources.Book.delete(body)
        "saveBook" -> writeWebBook(body, delete = false)
        "deleteBook" -> writeWebBook(body, delete = true)
        "saveBookProgress" -> writeWebProgress(body)
        "addLocalBook" -> importWebBook(parameters["fileName"]?.firstOrNull(), files["fileData"])
        "saveReadConfig" -> writeWebReadConfig(body)
        "saveRssSource" -> WebSources.Rss.save(body, batch = false)
        "saveRssSources" -> WebSources.Rss.save(body, batch = true)
        "deleteRssSources" -> WebSources.Rss.delete(body)
        "saveReplaceRule" -> writeWebRule(body, delete = false)
        "deleteReplaceRule" -> writeWebRule(body, delete = true)
        "testReplaceRule" -> previewWebRule(body)
        else -> null
    }
}
