package com.farfarfun.funread

import com.farfarfun.funread.api.hasSaveFields
import com.farfarfun.funread.api.renderJson
import com.farfarfun.funread.api.RssFavoritesApi.Fields
import com.farfarfun.funread.api.favoriteFields
import com.farfarfun.funread.api.writeAllBookmarks
import com.farfarfun.funread.api.writeBookBookmarks
import com.farfarfun.funread.data.entities.Bookmark
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.data.entities.BookProgress
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.ui.rss.read.RssHtml
import com.farfarfun.funread.ui.rss.read.ReferenceRssHtml
import com.farfarfun.funread.help.http.CookieStore
import com.farfarfun.funread.help.http.webViewContent
import com.farfarfun.funread.utils.unescapeHtml4
import com.farfarfun.funread.constant.localTimestamp
import org.apache.commons.lang3.time.FastDateFormat
import org.apache.commons.text.StringEscapeUtils
import org.apache.commons.text.translate.EntityArrays
import org.junit.Assert.assertThrows
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.WebPage
import com.farfarfun.funread.utils.WebTarget
import com.farfarfun.funread.utils.fromJsonObject
import com.farfarfun.funread.web.socket.SocketCommand
import com.farfarfun.funread.web.socket.socketCommand
import com.farfarfun.funread.web.originalHostAllowed
import com.farfarfun.funread.web.hostAllowed
import com.farfarfun.funread.web.utils.OriginalWebAsset
import com.farfarfun.funread.help.http.legacyCookieToMap
import com.farfarfun.funread.help.http.CookieManager
import com.farfarfun.funread.web.utils.WebAsset
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.io.File

private const val RECORD_PAGE = 0

private const val BOOKMARK_SECTIONS = 1

private const val FAVORITE_GROUPS = 3

class WebAssetParityTest {
    @Test
    fun recordPagesKeepGlobalTimeAndStableTiesAcrossSortOrders() {
        val records = listOf("甲", "乙", "丙").mapIndexed { i, name ->
            mapOf("bookName" to name, "readTime" to if (i == 0) 1000 else 3000,
                "lastRead" to if (i == 2) 10 else 0, "date" to "today")
        }
        for ((sort, order) in listOf("甲乙丙", "乙丙甲", "丙甲乙").withIndex()) {
            val json = renderJson(RECORD_PAGE, mapOf(
                "total" to 60001, "sort" to sort, "records" to records
            ))
            val page = com.google.gson.JsonParser.parseString(json).asJsonObject
            assertEquals("1分钟", page["total"].asString)
            val rows = page.getAsJsonArray("rows")
            assertEquals(order, rows.joinToString("") { it.asJsonObject["name"].asString })
            assertEquals("today", rows.joinToString("") { it.asJsonObject["date"].asString })
        }
    }

    @Test
    fun bookmarksKeepDistinctSingleAndAllBookHeaders() {
        val mark = Bookmark(time = Long.MAX_VALUE, bookName = "雪", bookAuthor = "",
            chapterName = "序", bookText = "雪😀", content = "一\n二")
        val rows = listOf(mark)
        fun render(operation: Int, input: Any): String {
            val bytes = checkNotNull(NativeCore.appJson(operation, GSON.toJson(input).toByteArray()))
            return GSON.fromJson(bytes.decodeToString(), String::class.java)
        }
        val body = "#### 序\n\n###### 原文\n 雪😀\n\n###### 摘要\n 一\n二\n\n"
        val output = ByteArrayOutputStream()
        writeAllBookmarks(output, rows)
        assertArrayEquals(body.toByteArray(), output.toByteArray())
        output.reset()
        writeBookBookmarks(output, "雪", "", rows)
        assertArrayEquals("## 雪 \n\n$body".toByteArray(), output.toByteArray())
        assertEquals(body, render(NativeCore.BOOKMARK_MARKDOWN, rows))
        assertEquals("## 雪 \n\n$body", render(NativeCore.BOOK_MARKDOWN, listOf("雪", "", rows)))
        assertEquals(null, NativeCore.appJson(-1, "[]".toByteArray()))
        assertEquals(null, NativeCore.appJson(BOOKMARK_SECTIONS, "[{}]".toByteArray()))
    }

    @Test
    fun favoriteSnapshotPreservesSortedGroupsAndNewestFirstRows() {
        val old = Fields("标题", "分组")
        assertEquals(Fields(" 😀 ", "分组"), favoriteFields(old, Fields(" 😀 ", "　")))
        assertEquals(Fields("标题", "A"), favoriteFields(old, Fields("", "A")))
        val rows = listOf("B" to "New", "A" to "Other", "B" to "Old").map { (group, title) ->
            mapOf("group" to group, "title" to title, "origin" to "雪", "link" to title)
        }
        val json = checkNotNull(NativeCore.appJson(FAVORITE_GROUPS, GSON.toJson(rows).toByteArray())).decodeToString()
        val groups = com.google.gson.JsonParser.parseString(json).asJsonObject
        assertEquals(listOf("A", "B"), groups.keySet().toList())
        assertEquals(listOf("New", "Old"), groups.getAsJsonArray("B").map { it.asJsonObject["title"].asString })
        assertEquals(null, NativeCore.appJson(FAVORITE_GROUPS, "[{}]".toByteArray()))
    }

    @Test
    fun webLinksKeepTheOriginalPerPageConfirmationRules() {
        val schemes = listOf(null, "", "http", "https", "jsbridge", "funread", "legado", "yuedu",
            "HTTP", "FunRead", "file", "mailto", "data", "intent", " https", "http\u0000", "雪")
        for (scheme in schemes) {
            val web = scheme == "http" || scheme == "https"
            val external = if (web) WebTarget.PAGE else WebTarget.CONFIRM
            assertEquals(external, WebPage.LOGIN.target(scheme))
            assertEquals(if (scheme == "funread") WebTarget.IMPORT else external, WebPage.BROWSER.target(scheme))
            assertEquals(when (scheme) {
                "jsbridge" -> WebTarget.PAGE
                "funread", "legado", "yuedu" -> WebTarget.IMPORT
                else -> external
            }, WebPage.RSS.target(scheme))
        }
    }

    @Test
    fun webTitlesDistinguishRssBlankPagesAndSubstringsFromBrowserTitles() {
        val fields = listOf("", " ", "\u00a0\u3000", "about:blank", "雪", "https://雪/😀", "\ud83d", "😀")
        val urls = fields + listOf(null)
        for (title in fields) for (url in urls) for (current in urls) {
            val valid = title != url && title != current && title.isNotBlank()
            assertEquals(valid, WebPage.BROWSER.useTitle(title, url, current))
            if (url != null) {
                assertEquals(valid && url != "about:blank" && !url.contains(title),
                    WebPage.RSS.useTitle(title, url, current))
            }
        }
    }

    @Test
    fun rssPageStylesAndArticleWhitespaceMatchTemplateIndentation() {
        val lines = listOf("", "\n", "\r", "\r\n", "\r\n\n", "\n  \n", "\n\u00a0\t\u3000", "\n" + " ".repeat(22))
        for (separator in lines) {
            val styles = listOf(null, "", "   ", "img{width:20%}", "a$separator b", "$separator\uD800", "p$separator")
            for (style in styles) {
                for (body in listOf("", "雪😀", "<style>x</style>", "<STYLE>", "<style media='x'>", "\uDFFF")) {
                    for (content in listOf(body + separator, separator + body, body + separator + "乙")) {
                        val expected = ReferenceRssHtml.legacy(content, style)
                        val native = NativeCore.rssHtml(content.toCharArray(), style.orEmpty().toCharArray())
                        assertEquals(expected, native?.concatToString())
                        assertEquals(expected, RssHtml.render(content, style))
                    }
                }
            }
        }
    }

    @Test
    fun singleAndBatchWritesKeepDistinctBlankRulesForBothSourceKinds() {
        val values = listOf("", " ", "\r\n", "\u001c", "\u0085", "\u00a0", "\u200b", "\u3000", "\ud800", "雪😀")
        for (name in values) for (url in values) {
            val book = BookSource(bookSourceName = name, bookSourceUrl = url)
            val feed = RssSource(sourceName = name, sourceUrl = url)
            for (batch in listOf(true, false)) {
                val expected = if (batch) name.isNotBlank() && url.isNotBlank()
                    else name.isNotEmpty() && url.isNotEmpty()
                assertEquals(expected, book.hasSaveFields(batch))
                assertEquals(expected, feed.hasSaveFields(batch))
            }
        }
        val missing = GSON.fromJsonObject<BookSource>("""{"bookSourceName":null,"bookSourceUrl":"x"}""").getOrThrow()
        assertEquals(false, missing.hasSaveFields(false))
        assertEquals(runCatching { missing.bookSourceName.isNotBlank() }.exceptionOrNull()?.javaClass,
            runCatching { missing.hasSaveFields(true) }.exceptionOrNull()?.javaClass)
    }

    @Test
    fun webDavUploadsMatchGsonBytesInBothFieldOrders() {
        val positions = listOf(Int.MIN_VALUE, -1, 0, 1, Int.MAX_VALUE)
        val times = listOf(Long.MIN_VALUE, 0L, 1700000000000L, Long.MAX_VALUE)
        val controls = (0..31).map { it.toChar() }.joinToString("")
        for (index in positions) for (pos in positions) for (time in times) {
            for (title in listOf(null, "", "𠮷😀\"雪\n", "$controls\u2028\u2029")) {
                val row = BookProgress("山海<&=>", "林\\雪", index, pos, time, title)
                val expected = GSON.toJson(row).toByteArray()
                assertArrayEquals(expected, row.uploadBytes())
                val fields = GSON.toJsonTree(row).asJsonObject.entrySet().associate { it.key to it.value }
                for (sorted in listOf(false, true)) {
                    val bytes = NativeCore.writeProgress(row.name.toCharArray(), row.author.toCharArray(),
                        index, pos, time, title?.toCharArray(), sorted)
                    assertArrayEquals(if (sorted) GSON.toJson(fields.toSortedMap()).toByteArray() else expected, bytes)
                }
            }
        }
        for (title in listOf("\ud800", "\udfff")) {
            val row = BookProgress("书", "作者", 1, 2, 3, title)
            assertArrayEquals(GSON.toJson(row).toByteArray(), NativeCore.writeProgress(row.name.toCharArray(), row.author.toCharArray(),
                1, 2, 3, title.toCharArray(), false))
            assertArrayEquals(GSON.toJson(row).toByteArray(), row.uploadBytes())
        }
    }

    @Test
    fun browserAndWebDavProgressMatchGsonIncludingLegacyNumbers() {
        val positions = listOf(Int.MIN_VALUE, -1, 0, 1, Int.MAX_VALUE)
        val times = listOf(Long.MIN_VALUE, 0L, 1700000000000L, Long.MAX_VALUE)
        for (index in positions) for (pos in positions) for (time in times) {
            for (title in listOf(null, "", "𠮷😀\u0000\"雪\n")) {
                val row = BookProgress("山海", "林\\雪", index, pos, time, title)
                val json = GSON.toJson(row)
                assertEquals(row, NativeCore.readProgress(json.toCharArray()))
                assertEquals(GSON.fromJsonObject<BookProgress>(json).getOrThrow(), BookProgress.decode(json).getOrThrow())
            }
        }
        val row = """{"name":"山海","author":"林","durChapterIndex":1,"durChapterPos":2,"durChapterTime":3}"""
        for (json in listOf("""{"name":"书","author":""}""", row.replace(":2", ":\"2\""),
            row.replace(":1", ":2147483648"), row.replace(":2", ":2.0"), row.replace(":1", ":1.25"),
            row.replace("山海", "\ud800"), row.replace("林", "\\udfff"),
            row.replace("}", ""","extra":true}"""), row.replace("}", ""","durChapterPos":7}"""),
            row.replace(":3", ":\"9223372036854775807\""), row.replace(":1", ":-2.3e3"),
            row.replace("}", ""","durChapterIndex":null,"durChapterPos":false,"durChapterTitle":3}"""))) {
            val expected = GSON.fromJsonObject<BookProgress>(json).getOrThrow()
            assertEquals(json, expected, NativeCore.readProgress(json.toCharArray()))
            assertEquals(json, expected, BookProgress.decode(json).getOrThrow())
        }
        // Missing identity used to be rejected just before the web write or after the DAV read.
        for (json in listOf(null, "", "{", "null", "{}", """{"name":"书"}""", """{"author":"林"}""",
            row.replace("\"林\"", "null"), row.replace(":3", ":3.5"), row + "{}", """["山海","林",1,2,3,null]""")) {
            if (json != null) assertEquals(null, NativeCore.readProgress(json.toCharArray()))
            assertTrue(BookProgress.decode(json).isFailure)
        }
    }

    @Test
    fun browserAndRssDismissVideoBeforeHistoryAndFullscreen() {
        val flags = listOf(false, true)
        for (custom in flags) for (back in flags) for (size in listOf(0, 1, 2, 100)) for (full in flags) {
            val expected = when {
                custom -> 1
                back && size > 1 -> 2
                full -> 3
                else -> 0
            }
            assertEquals(expected, NativeCore.webBack(custom, back, size, full))
        }
    }

    @Test
    fun fileNamesReaderClockAndScriptDatesMatchDeviceCalendar() {
        for (pattern in listOf("HH:mm", "yyyy/MM/dd HH:mm", "yy-MM-dd-HH-mm-ss")) {
            val expected = FastDateFormat.getInstance(pattern)
            val actual = localTimestamp(pattern)
            for (stamp in listOf(-1L, 0L, 951782400000L, 1700000000000L, 2147483648000L, 4102444800000L)) {
                assertEquals(expected.format(stamp), actual(stamp))
            }
        }
    }

    @Test
    fun html4SourceRulesDecodeAllNamesAndKeepUnknownReferencesLiteral() {
        val names = EntityArrays.BASIC_UNESCAPE.keys + EntityArrays.ISO8859_1_UNESCAPE.keys +
            EntityArrays.HTML40_EXTENDED_UNESCAPE.keys
        for (name in names) {
            val text = "雪😀$name&am$name$name"
            assertEquals(text, StringEscapeUtils.unescapeHtml4(text), unescapeHtml4(text))
        }
        for (entity in listOf("amp;lt;", "apos;", "AMP;", "#0;", "#000065;", "#xd800;", "#X1F600;",
            "#x;", "#a;", "#123", "#2147483648;", "#xFFFFFFFFFFFFFFFF;", "#x10ffff;", "#-1;")) {
            val text = "\udfff&$entity&copy;\ud800"
            assertEquals(entity, StringEscapeUtils.unescapeHtml4(text), unescapeHtml4(text))
        }
        for (text in listOf("&#1114112;", "&#x7fffffff;")) {
            assertThrows(IllegalArgumentException::class.java) { StringEscapeUtils.unescapeHtml4(text) }
            assertThrows(IllegalArgumentException::class.java) { unescapeHtml4(text) }
        }
    }

    @Test
    fun webViewResultsKeepQuotesInRssAndBackgroundScripts() {
        val parts = listOf("", "雪😀", "\"", "\"\"", "\r\n", "\b\t", "/", "\\", "\\u00a0", "\u0000", "<&>")
        for (a in parts) for (b in parts) for (c in parts) {
            val json = GSON.toJson(a + b + c)
            assertEquals(a + b + c, webViewContent(json, false))
            assertEquals((a + b + c).trim('"'), webViewContent(json, true))
            assertEquals(StringEscapeUtils.unescapeJson(json).replace("^\"|\"$".toRegex(), ""), webViewContent(json))
        }
        for (json in listOf("null", "123", "\"\\ud800\"", "\"\udfff\"", "[\"\\n\"]", "\"\\f\" ",
            "\"a\"\r\n", "x\"\u0085", "\"\"", "\\u+0030\\uuu96ea\\u-001", "\\u０ＦＥＤ", "\\u٣١٢٤",
            "\\477\\377\\007\\37\\8\\0\\'\\q\\", "\\\\u2211", "\\udfff\\ud800", "文\\😀")) {
            val decoded = StringEscapeUtils.unescapeJson(json)
            assertEquals(decoded.replace("^\"|\"$".toRegex(), ""), webViewContent(json))
            assertEquals(decoded.trim('"'), webViewContent(json, true))
        }
    }

    @Test
    fun incompleteScriptUnicodeEscapesAreRejected() {
        for (text in listOf("\\u", "a\\u00", "\\uuu+x100", "\"\\uGGGG\"")) {
            assertThrows(IllegalArgumentException::class.java) { StringEscapeUtils.unescapeJson(text) }
            assertThrows(IllegalArgumentException::class.java) { webViewContent(text) }
        }
    }

    @Test
    fun cookieFieldsKeepOrderBlankHandlingAndRepeatedNames() {
        val parts = listOf("", "=v", "  =", "a=foo", "b=bar", "a===", "a=\t", "b=null",
            "a=\u0000", "a=\u00a0", " = 😀=  ", " 雪 =\u3000a", "x=\uD800", "bad", "x=\r\n ")
        for (a in parts) for (b in parts) for (c in parts) {
            val raw = "$a;$b;$c;"
            val expected = legacyCookieToMap(raw)
            val actual = CookieStore.cookieToMap(raw)
            assertEquals(raw, expected.toList(), actual.toList())
            val merged = CookieManager.mergeCookiesToMap(a, null, b, c)
            assertEquals(raw, expected.toList(), merged.toList())
            assertEquals(raw, CookieStore.mapToCookie(expected), CookieStore.mapToCookie(actual))
        }
    }

    @Test
    fun socketCommandsMatchTheOriginalGsonMap() {
        val fields = listOf("", " ", "{}", "::", "雪😀", "\u0000", "\"\\\n", "https://[::1]/?a=1")
        for (tag in fields) for (key in fields) {
            val payload = GSON.toJson(mapOf("tag" to tag, "key" to key))
            assertEquals(listOf("tag", tag, "key", key), NativeCore.ruleFields(payload.toCharArray())?.toList())
            assertEquals(SocketCommand(tag, key), socketCommand(payload))
        }
        for (payload in listOf("{}", "[]", "{key:'雪'}", "{bad}", """{"key":5}""", """{"tag":null}""",
            """{"key":true,"tag":"a","extra":42}""", """[["tag","url"]]""", """{"key":"a","key":"b"}""",
            """{"tag":null,"key":""}""", """{"key":null,"key":"next"}""",
            """{"key":[1,true,null],"tag":{"quote":"a\"b","emoji":"😀"}}""",
            """[["key","a"],["tag",12.34e+5]]""", """[["key"]]""", """["a","b"]""")) {
            val original = GSON.fromJsonObject<Map<String, String>>(payload).getOrNull()
            assertEquals(payload, original?.let { SocketCommand(it["tag"], it["key"]) }, socketCommand(payload))
        }
    }

    @Test
    fun httpAndWebSocketUseTheOriginalHostPolicy() {
        fun compare(host: String) {
            for (request in listOf(null, host, "reader.example")) {
                assertEquals(host, originalHostAllowed(host, request),
                    hostAllowed(host, request))
            }
        }
        listOf("localhost", "127.0.0.1", "127.0.0.2", "[::1]", "::1", "reader.example",
            "１０.０.２.１", "１２７.０.０.１", "10.0", "10.1.2.3.4", "10.00.01.002", "10.-0.2.3", "10.+1.2.3").forEach(::compare)
        for (a in listOf(0, 10, 127, 169, 172, 192, 255)) {
            for (b in -1..256) for (d in listOf(-1, 0, 255, 256)) compare("$a.$b.1.$d")
        }
    }

    @Test
    fun staticFilesAndPathSegments() {
        assertEquals("application/wasm", WebAsset.mime("web/flutter/canvaskit/canvaskit.wasm"))
        assertEquals("font/otf", WebAsset.mime("web/flutter/assets/fonts/NotoSansCJKsc-Regular.otf"))
        val root = File("src/main/assets/web")
        for (path in listOf("index.html", "vue", "vue/index.html", "flutter", "uploadBook", "uploadBook/index.html")) {
            assertEquals(path, "flutter/index.html", WebAsset.entry(path))
        }
        for (path in listOf("help", "help/index.html")) {
            assertEquals(path, "flutter/help/entry.html", WebAsset.entry(path))
        }
        for (path in listOf("favicon.ico", "vue/favicon.ico")) {
            assertEquals(path, "flutter/favicon.ico", WebAsset.entry(path))
        }
        for (path in listOf("flutter/index.html", "flutter/help/entry.html", "help/md/appHelp.md",
            "flutter/favicon.ico", "flutter/assets/schemas/book.json", "flutter/assets/schemas/rss.json")) {
            assertEquals(path, WebAsset.entry(path))
            assertTrue(path, root.resolve(path).isFile)
        }
        root.walkTopDown().filter { it.isFile }.forEach { file ->
            val path = file.relativeTo(root).invariantSeparatorsPath
            assertEquals(path, WebAsset.path("/$path"))
            assertEquals(OriginalWebAsset.originalMime(path), WebAsset.mime(path))
        }
        val names = listOf("", ".", "..", "...", "abc", "雪😀", "A.MJS", ".json", "x.html", "a.b.c")
        for (first in names) for (last in names) for (sep in listOf("/", "//", "\\", "/./")) {
            val path = "$first$sep$last"
            val old = runCatching { OriginalWebAsset.originalPath(path) }
            val new = runCatching { WebAsset.path(path) }
            assertEquals(path, old.getOrNull(), new.getOrNull())
            assertEquals(path, old.exceptionOrNull()?.javaClass, new.exceptionOrNull()?.javaClass)
        }
        for (ext in "html htm js mjs css json md txt xml svg ico png jpg jpeg gif webp woff woff2 ttf otf wasm eot bin".split(" ")) {
            val path = "foo.bar/name.${ext.uppercase()}"
            assertEquals(path, OriginalWebAsset.originalMime(path), WebAsset.mime(path))
        }
    }
}
