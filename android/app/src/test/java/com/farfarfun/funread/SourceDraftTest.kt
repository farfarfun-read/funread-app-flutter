package com.farfarfun.funread

import com.farfarfun.funread.api.DraftFields
import com.farfarfun.funread.api.SourceOptions
import com.farfarfun.funread.api.bookSourceDraft
import com.farfarfun.funread.api.rssSourceDraft
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.data.entities.rule.BookInfoRule
import com.farfarfun.funread.data.entities.rule.ExploreRule
import com.farfarfun.funread.data.entities.rule.ReviewRule
import com.farfarfun.funread.data.entities.rule.SearchRule
import com.farfarfun.funread.utils.isTrue
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class SourceDraftTest {
    private val options = SourceOptions(false, true, false, 2)
    private fun fields(vararg values: Pair<String, String>) = DraftFields(mapOf(*values))

    @Test
    fun bookTabsUseTheirOwnParentAndKeepHiddenValues() {
        val original = BookSource(customOrder = 9, ruleSearch = SearchRule(name = "old", updateTime = "time"))
        val draft = bookSourceDraft(original, options, true,
            fields("bookSourceName" to "  雪 ", "bookSourceGroup" to "　"),
            fields("name" to "a", "bookList" to "$.items"),
            fields("name" to "h1", "coverUrl" to "img", "bookUrl" to "a"),
            fields("name" to "h2", "tocUrl" to "//a"),
            fields("chapterUrl" to "a", "updateTime" to "span"),
            fields("content" to "div", "webJs" to "  function() {} "))
        assertEquals("  雪 ", draft.bookSourceName)
        assertNull(draft.bookSourceGroup)
        assertEquals("", draft.bookSourceUrl)
        assertEquals(9, draft.customOrder)
        assertEquals(2, draft.bookSourceType)
        assertEquals("old", original.ruleSearch?.name)
        assertEquals("time", draft.ruleSearch?.updateTime)
        assertEquals("a", draft.ruleSearch?.name)
        assertEquals("h1@text", draft.ruleExplore?.name)
        assertEquals("img@src", draft.ruleExplore?.coverUrl)
        assertEquals("a@href", draft.ruleExplore?.bookUrl)
        assertEquals("h2@text", draft.ruleBookInfo?.name)
        assertEquals("//a//@href", draft.ruleBookInfo?.tocUrl)
        assertEquals("a@href", draft.ruleToc?.chapterUrl)
        assertEquals("span", draft.ruleToc?.updateTime)
        assertEquals("div@text", draft.ruleContent?.content)
        assertEquals("  function() {} ", draft.ruleContent?.webJs)
    }

    @Test
    fun feedLinksUseTextAndWebContentInheritsTheArticleSelector() {
        fun draft(parent: String, complete: Boolean) = rssSourceDraft(
            RssSource(loginCheckJs = "keep"), options, complete, fields(),
            fields("ruleArticles" to parent, "ruleLink" to "a", "ruleImage" to "img", "ruleNextPage" to "a"),
            fields("enableJs" to "true", "loadWithBaseUrl" to "false", "ruleContent" to "div")
        )
        val feed = draft("li", true)
        assertEquals("keep", feed.loginCheckJs)
        assertEquals(true, feed.singleUrl)
        assertEquals(false, feed.enabled)
        assertEquals(true, feed.enableJs)
        assertEquals(false, feed.loadWithBaseUrl)
        assertEquals("a@text", feed.ruleLink)
        assertEquals("img@src", feed.ruleImage)
        assertEquals("a@href", feed.ruleNextPage)
        assertEquals("div@text", feed.ruleContent)
        assertEquals("div", draft("$.items", true).ruleContent)
        assertEquals("a", draft("li", false).ruleNextPage)
    }

    @Test
    fun omittedAndClearedFieldsStayDistinctAcrossTheNativeRoundTrip() {
        val unusual = "雪😀\uD800a\uDFFF\uE000\uE001\uE800\u0000"
        val original = BookSource(
            bookSourceName = "keep", bookSourceUrl = "clear", bookSourceGroup = "clear",
            customOrder = 11, lastUpdateTime = Long.MAX_VALUE, weight = 42, exploreScreen = unusual,
            ruleSearch = SearchRule(bookList = "$.items", name = "old", author = "keep"),
            ruleExplore = ExploreRule(updateTime = "explore"),
            ruleBookInfo = BookInfoRule(updateTime = "info"),
            ruleReview = ReviewRule(avatarRule = unusual)
        )
        val base = DraftFields(mapOf("bookSourceUrl" to "　", "bookSourceGroup" to null, "jsLib" to unusual))
        val draft = bookSourceDraft(original, options.copy(type = -1), true, base,
            fields("name" to "h1"), fields(), fields("intro" to unusual), fields(), fields())
        assertEquals("keep", draft.bookSourceName)
        assertEquals("", draft.bookSourceUrl)
        assertNull(draft.bookSourceGroup)
        assertEquals(0, draft.bookSourceType)
        assertEquals(11, draft.customOrder)
        assertEquals(Long.MAX_VALUE, draft.lastUpdateTime)
        assertEquals(42, draft.weight)
        assertEquals(unusual, draft.exploreScreen)
        assertEquals(unusual, draft.jsLib)
        assertEquals(unusual, draft.ruleReview?.avatarRule)
        assertEquals("h1", draft.ruleSearch?.name)
        assertEquals("keep", draft.ruleSearch?.author)
        assertEquals("explore", draft.ruleExplore?.updateTime)
        assertEquals("info", draft.ruleBookInfo?.updateTime)
        assertEquals("$unusual@text", draft.ruleBookInfo?.intro)
        assertEquals("old", original.ruleSearch?.name)
        assertEquals("clear", original.bookSourceGroup)
    }

    @Test
    fun completedFieldsUseTheSamePlatformWordClassesAndLineEndings() {
        val selector = "img.书"
        for (rule in listOf(selector, "img[x]||img[y]", "a\r\n", "a\u2028##x", "a\n", "img[]")) {
            val source = rssSourceDraft(
                null, options, true, fields(), fields("ruleTitle" to rule),
                fields("ruleContent" to rule, "enableJs" to " falſe ", "loadWithBaseUrl" to "not")
            )
            val expected = OriginalRuleComplete.original(rule, null, 1)
            assertEquals(expected, source.ruleTitle)
            assertEquals(expected, source.ruleContent)
            assertEquals(" falſe ".isTrue(), source.enableJs)
            assertEquals(false, source.loadWithBaseUrl)
        }
        val book = bookSourceDraft(null, options.copy(type = 3), true, fields(), fields(),
            fields("name" to selector), fields(), fields(), fields())
        assertEquals(3, book.bookSourceType)
        assertEquals(180000L, book.respondTime)
        assertEquals(OriginalRuleComplete.original(selector, null, 1), book.ruleExplore?.name)
    }
}
