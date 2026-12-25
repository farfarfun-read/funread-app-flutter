package com.farfarfun.funread.api

import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.data.entities.rule.BookInfoRule
import com.farfarfun.funread.data.entities.rule.BookListRule
import com.farfarfun.funread.data.entities.rule.ContentRule
import com.farfarfun.funread.data.entities.rule.ExploreRule
import com.farfarfun.funread.data.entities.rule.SearchRule
import com.farfarfun.funread.data.entities.rule.TocRule
import com.farfarfun.funread.help.RuleComplete
import com.farfarfun.funread.utils.isTrue

internal data class SourceOptions(val enabled: Boolean, val explore: Boolean, val cookies: Boolean, val type: Int = 0)

internal class DraftFields(private val values: Map<String, String?>) {
    operator fun get(key: String) = values[key]?.takeUnless { it.isBlank() }
}

internal fun bookSourceDraft(
    original: BookSource?, options: SourceOptions, autoComplete: Boolean,
    base: DraftFields, search: DraftFields, explore: DraftFields,
    info: DraftFields, toc: DraftFields, content: DraftFields
): BookSource {
    fun DraftFields.rule(key: String, previous: String? = null, type: Int = 1) =
        if (autoComplete) RuleComplete.autoComplete(this[key], previous, type) else this[key]

    fun BookListRule.populate(fields: DraftFields) {
        bookList = fields["bookList"]
        name = fields.rule("name", bookList)
        author = fields.rule("author", bookList)
        kind = fields.rule("kind", bookList)
        intro = fields.rule("intro", bookList)
        wordCount = fields.rule("wordCount", bookList)
        lastChapter = fields.rule("lastChapter", bookList)
        coverUrl = fields.rule("coverUrl", bookList, 3)
        bookUrl = fields.rule("bookUrl", bookList, 2)
    }

    val init = info["init"]
    val chapters = toc["chapterList"]
    return (original ?: BookSource()).copy(
        enabled = options.enabled, enabledExplore = options.explore, enabledCookieJar = options.cookies,
        bookSourceType = options.type.takeIf { it in 0..3 } ?: 0,
        bookSourceUrl = base["bookSourceUrl"].orEmpty(), bookSourceName = base["bookSourceName"].orEmpty(),
        bookSourceGroup = base["bookSourceGroup"], bookSourceComment = base["bookSourceComment"],
        loginUrl = base["loginUrl"], loginUi = base["loginUi"], loginCheckJs = base["loginCheckJs"],
        coverDecodeJs = base["coverDecodeJs"], bookUrlPattern = base["bookUrlPattern"],
        header = base["header"], concurrentRate = base["concurrentRate"],
        variableComment = base["variableComment"], jsLib = base["jsLib"],
        searchUrl = search["searchUrl"], exploreUrl = explore["exploreUrl"],
        ruleSearch = SearchRule(checkKeyWord = search["checkKeyWord"],
            updateTime = original?.ruleSearch?.updateTime).apply { populate(search) },
        ruleExplore = ExploreRule(updateTime = original?.ruleExplore?.updateTime).apply { populate(explore) },
        ruleBookInfo = BookInfoRule(
            init = init, name = info.rule("name", init), author = info.rule("author", init),
            kind = info.rule("kind", init), intro = info.rule("intro", init),
            wordCount = info.rule("wordCount", init), lastChapter = info.rule("lastChapter", init),
            coverUrl = info.rule("coverUrl", init, 3), tocUrl = info.rule("tocUrl", init, 2),
            canReName = info["canReName"], downloadUrls = info.rule("downloadUrls", init),
            updateTime = original?.ruleBookInfo?.updateTime
        ),
        ruleToc = TocRule(
            preUpdateJs = toc["preUpdateJs"], chapterList = chapters,
            chapterName = toc.rule("chapterName", chapters), chapterUrl = toc.rule("chapterUrl", chapters, 2),
            formatJs = toc["formatJs"], isVolume = toc["isVolume"], updateTime = toc["updateTime"],
            isVip = toc["isVip"], isPay = toc["isPay"], nextTocUrl = toc.rule("nextTocUrl", chapters, 2)
        ),
        ruleContent = ContentRule(
            content = content.rule("content"), title = content.rule("title"),
            nextContentUrl = content.rule("nextContentUrl", type = 2), webJs = content["webJs"],
            sourceRegex = content["sourceRegex"], replaceRegex = content["replaceRegex"],
            imageStyle = content["imageStyle"], imageDecode = content["imageDecode"], payAction = content["payAction"]
        )
    )
}

internal fun rssSourceDraft(
    original: RssSource?, options: SourceOptions, autoComplete: Boolean,
    base: DraftFields, list: DraftFields, web: DraftFields
): RssSource {
    val articles = list["ruleArticles"]
    fun rule(key: String, type: Int = 1, fields: DraftFields = list) =
        if (autoComplete) RuleComplete.autoComplete(fields[key], articles, type) else fields[key]

    return (original ?: RssSource()).copy(
        enabled = options.enabled, singleUrl = options.explore, enabledCookieJar = options.cookies,
        sourceName = base["sourceName"].orEmpty(), sourceUrl = base["sourceUrl"].orEmpty(),
        sourceIcon = base["sourceIcon"].orEmpty(), sourceGroup = base["sourceGroup"],
        sourceComment = base["sourceComment"], loginUrl = base["loginUrl"], loginUi = base["loginUi"],
        coverDecodeJs = base["coverDecodeJs"], header = base["header"], variableComment = base["variableComment"],
        concurrentRate = base["concurrentRate"], sortUrl = base["sortUrl"], jsLib = base["jsLib"],
        ruleArticles = articles, ruleNextPage = rule("ruleNextPage", 2), ruleTitle = rule("ruleTitle"),
        rulePubDate = rule("rulePubDate"), ruleDescription = rule("ruleDescription"),
        ruleImage = rule("ruleImage", 3), ruleLink = rule("ruleLink"),
        enableJs = web["enableJs"].isTrue(), loadWithBaseUrl = web["loadWithBaseUrl"].isTrue(),
        ruleContent = rule("ruleContent", fields = web), style = web["style"], injectJs = web["injectJs"],
        contentWhitelist = web["contentWhitelist"], contentBlacklist = web["contentBlacklist"],
        shouldOverrideUrlLoading = web["shouldOverrideUrlLoading"]
    )
}
