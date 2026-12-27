package com.farfarfun.funread

import com.farfarfun.funread.model.analyzeRule.expandRule
import com.farfarfun.funread.model.analyzeRule.RequestOptions
import com.farfarfun.funread.model.analyzeRule.requestOptions
import com.farfarfun.funread.model.analyzeRule.splitRule
import com.farfarfun.funread.model.analyzeRule.AnalyzeRule.Mode
import com.farfarfun.funread.model.analyzeRule.AnalyzeUrl
import com.farfarfun.funread.model.analyzeRule.branches
import com.farfarfun.funread.model.analyzeRule.AnalyzeByJSonPath
import com.farfarfun.funread.model.analyzeRule.AnalyzeByXPath
import com.farfarfun.funread.model.analyzeRule.AnalyzeByRegex
import com.farfarfun.funread.model.analyzeRule.AnalyzeByJSoup
import com.farfarfun.funread.model.analyzeRule.selectElements
import org.jsoup.Jsoup
import com.farfarfun.funread.model.analyzeRule.renderRule
import com.farfarfun.funread.model.analyzeRule.resolvePage
import com.farfarfun.funread.model.debugTarget
import com.farfarfun.funread.help.source.decodeRuleMap
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.GSONStrict
import com.farfarfun.funread.utils.fromJsonObject
import com.farfarfun.funread.utils.isAbsUrl
import com.farfarfun.funread.utils.isJson
import com.farfarfun.funread.utils.isJsonArray
import com.farfarfun.funread.utils.isJsonObject
import com.farfarfun.funread.utils.isXml
import com.farfarfun.funread.utils.isTrue
import com.farfarfun.funread.utils.HtmlFormatter
import com.farfarfun.funread.data.entities.rule.ExploreKind
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.help.source.parseExploreKinds
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.ConcurrentRateLimiter
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class RuleParityTest {
    private fun prepare(input: String, json: Boolean = false, unicode: Boolean = false, mode: Mode = Mode.Default) =
        checkNotNull(NativeCore.prepareRule(input.toCharArray(), mode.ordinal, json, unicode))

    @Test
    fun cancelledWaitersCannotReleaseAnotherRequest() = runBlocking {
        val key = "https://cancel.invalid/"
        val interval = "5000".toCharArray()
        val source = BookSource(bookSourceUrl = key, concurrentRate = "5000")
        val limiter = ConcurrentRateLimiter(source)
        val owner = launch(start = CoroutineStart.UNDISPATCHED) { limiter.withLimit { awaitCancellation() } }
        val waiter = launch(start = CoroutineStart.UNDISPATCHED) { limiter.withLimit { error("unexpected request") } }
        waiter.cancelAndJoin()
        assertEquals(5000, NativeCore.sourceWait(key, interval, Long.MAX_VALUE))
        source.bookSourceUrl = "https://changed.invalid/"
        owner.cancelAndJoin()
        assertEquals(0, NativeCore.sourceWait(key, interval, Long.MAX_VALUE))
        assertEquals(0, NativeCore.sourceWait(key, null, 0))
        val failed = runCatching { limiter.withLimitBlocking { error("network") } }
        assertEquals("network", failed.exceptionOrNull()?.message)
        assertEquals(0, NativeCore.sourceWait(source.bookSourceUrl, interval, Long.MAX_VALUE))
        assertEquals(0, NativeCore.sourceWait(source.bookSourceUrl, null, 0))
    }

    @Test
    fun sourcePagingAndTimingUseTheNativeRules() {
        assertEquals(-2, NativeCore.listPrefix("-+".toCharArray(), false))
        assertEquals(-1, NativeCore.listPrefix("-+".toCharArray(), true))
        assertEquals(2, NativeCore.sourcePage(2, true, true, true))
        assertEquals(0, NativeCore.sourcePage(2, false, false, true))
        assertEquals(1, NativeCore.sourcePage(2, false, false, false))
        val text = " 　行😀 \r\n\n\uD800　\n"
        val lines = NativeCore.sourceLines(text.toCharArray(), false)!!
        assertEquals("行😀\n\n\uD800\n", lines.concatToString())
        assertEquals("　　行😀\n　　\n　　\uD800\n　　", NativeCore.sourceLines(lines, true)!!.concatToString())
        val key = "书源😀\u0000"
        val interval = "５０".toCharArray()
        assertEquals(0, NativeCore.sourceWait(key, interval, 100))
        assertEquals(50, NativeCore.sourceWait(key, interval, 200))
        assertEquals(0, NativeCore.sourceWait(key, null, 0))
        assertEquals(43, NativeCore.sourceWait(key, interval, 107))
        val window = "1/100".toCharArray()
        assertEquals(-1, NativeCore.sourceWait(key, window, 111))
        assertEquals(-1, NativeCore.sourceWait(key, window, 112))
        assertEquals(98, NativeCore.sourceWait(key, window, 113))
    }

    @Test
    fun directTextNodesAreJoinedPerElementWithoutNestedText() {
        val values = listOf(" ", "\t雪😀\n", "", "\u00a0", "\u0000", "\uD801", " a b ", "\u3000") +
            List(2048) { " \t" + it % 21 + " " }
        val expected = values.map { it.trim { unit -> unit <= ' ' } }.filter { it.isNotEmpty() }.joinToString("\n")
        assertEquals(expected, NativeCore.selectorText(Array(values.size) { values[it].toCharArray() })?.concatToString())
        val doc = Jsoup.parse("<p> 甲 <b>ignore</b> 甲 <i></i> 乙 </p><p> <b>ignore</b> </p><p> 雪😀 </p>")
        val rows = listOf("甲\n甲\n乙", "雪😀")
        for (rule in listOf("@CSS:p@textNodes", "tag.p@textNodes")) {
            assertEquals(rows, AnalyzeByJSoup(doc).getStringList(rule))
        }
    }

    @Test
    fun attributeResultsKeepFirstOccurrencesAndSkipOnlyBlankValues() {
        val edges = listOf("", " ", "\u2007", "\u00A0\u3000", "\u0085", "\u0000", "\uD800", "\uD801",
            "a", "A", " a", "a ", "雪😀", "Aa", "BB")
        val values = edges + List(4096) { "/book/" + it % 1023 } + edges.reversed()
        val seen = hashSetOf<String>()
        val expected = values.indices.filter { values[it].isNotBlank() && seen.add(values[it]) }
        assertEquals(expected, NativeCore.selectorAttributes(Array(values.size) { values[it].toCharArray() })?.toList())
        val doc = Jsoup.parse("<main></main>")
        val main = doc.selectFirst("main")!!
        for (value in values) main.appendElement("a").attr("href", value)
        assertEquals(expected.map { values[it] }, AnalyzeByJSoup(doc).getStringList("@CSS:a@href"))
    }

    @Test
    fun headerAndVariableMapsMatchGsonOrderWarningsAndCoercion() {
        val many = (1..2048).associate { "a$it" to "雪😀$it" }
        for (row in listOf(emptyMap(), linkedMapOf("z" to " ", "Cookie" to "a=b", "cookie" to "a=c",
            "\n" to "\u0000", "" to "😀"), many)) {
            val json = GSON.toJson(row)
            assertEquals(row.size * 2, NativeCore.ruleFields(json.toCharArray())?.size)
            assertEquals(row.toList(), decodeRuleMap(json)?.toList())
        }
        for (json in listOf(
            "{key:'value'}", """{"a":1,"b":true,"c":null}""", """{"a":["1"],"b":{"k":2}}""",
            """{"b":null,"b":1}""", """{"x":{"b":2,"a":1,"b":false}}""",
            """{"k":["\u0000","\n","\u2028","😀","\uD800",1.50e3]}""",
            """[["a","b"],["k",null]]""", """[["k",true,3]]""",
            """{ /*note*/ k=>unquoted; 'a':TRUE, x:[1,,3,] }""", "# source\n{x:1}",
            """{"x":"one","\u0078":"two"}""", """{"x":"\uD800"}""", "{", "[]", "null", null
        )) {
            val strict = GSONStrict.fromJsonObject<Map<String, String>>(json).getOrNull()
            val fallback = GSON.fromJsonObject<Map<String, String>>(json).getOrNull()
            var warnings = 0
            assertEquals(fallback?.toList(), decodeRuleMap(json)?.toList())
            assertEquals((strict ?: fallback)?.toList(), decodeRuleMap(json) { warnings++ }?.toList())
            assertEquals(json, if (strict == null && fallback != null) 1 else 0, warnings)
        }
    }

    private class OriginalOptions(
        val method: String?, val charset: String?, val headers: Any?, val body: Any?,
        val origin: String?, val retry: Int?, val type: String?, val webView: Any?,
        val webJs: String?, val js: String?, val serverID: Long?, val webViewDelayTime: Long?
    ) {
        fun resolved() = RequestOptions(
            method, charset, when (headers) {
                is String -> GSON.fromJsonObject<Map<String, Any>>(headers).getOrNull()
                else -> headers as? Map<*, *>
            },
            body?.let { it as? String ?: GSON.toJson(it) }, origin, retry ?: 0, type,
            when (webView) { null, "", false, "false" -> false; else -> true },
            webJs, js, serverID, maxOf(0L, webViewDelayTime ?: 0L)
        )
    }

    @Test
    fun requestOptionsMatchGsonWithTheSameLenientWarnings() {
        fun compare(json: String) {
            val strict = GSONStrict.fromJsonObject<OriginalOptions>(json).getOrNull()
            val expected = strict ?: GSON.fromJsonObject<OriginalOptions>(json).getOrNull()
            var warnings = 0
            assertEquals(json, expected != null, NativeCore.requestOptions(json.toCharArray()) != null)
            val actual = requestOptions(json) { warnings++ }
            assertEquals(json, expected?.resolved(), actual)
            assertEquals(json, if (strict == null && expected != null) 1 else 0, warnings)
        }
        for (web in listOf("true", "false", "null", "\"false\"", "\"False\"", "\"\"")) {
            for (retry in listOf(Int.MIN_VALUE, -1, 0, 1, Int.MAX_VALUE)) {
                for (id in listOf(Long.MIN_VALUE, -1L, 0L, 1L, Long.MAX_VALUE)) {
                    compare("""{"method":"PoSt","charset":"gbk","headers":"{\"A\":\"雪\"}",
                        "body":"q=\u0000😀","origin":"https://域名","retry":$retry,"type":"image",
                        "webView":$web,"webJs":"let a=1","js":"result","serverID":$id,
                        "webViewDelayTime":$id}""")
                }
            }
        }
        compare("{}")
        listOf(
            "{method:'POST'}", """{"body":[{"q":"雪"}],"headers":{"z":2,"a":false}}""",
            """{"method":"\uD800"}""", """{"webView":0}""", """{"retry":"1"}""",
            """{"js":"a","js":"b"}""", """{"other":1}""", "[]", "{",
            """{"headers":{"Cookie":"x","a":[true,null]},"body":{"z":1.0,"k":"雪","arr":[1.2,2,null]}}""",
            """{"method":false,"origin":12,"type":["a",{"key":true}],"retry":-2.0}""",
            """{headers: {X: 1}, body: {k: true, n: 1.50e+3}, webView: false, js: 'q'}""",
            """{"serverID":"9223372036854775807","retry":2147483648}""",
            """{"webViewDelayTime":1.5}""", """{"retry":false}""", """{"retry":"abc"}"""
        ).forEach { compare(it) }
    }

    @Test
    fun sourceFormsOnlyCheckTrimmedOuterDelimiters() {
        val edges = listOf("", " ", "\n", "\u001c", "\u0085", "\u00a0", "\u2007", "\u3000", "\uFEFF", "\uD800")
        for (left in edges) for (right in edges) {
            for (body in listOf("", "x=1", "{", "[]", "{}", "<>", "{bad}", "[雪😀]", "<a/>", "[}", "<x]", "{\"x\":1}")) {
                val value = left + body + right
                val expected = !value.isJson() && !value.isXml()
                val kind = when {
                    value.isBlank() -> 0
                    value.isJsonObject() -> 2
                    value.isJsonArray() -> 3
                    value.isXml() -> 4
                    else -> 1
                }
                assertEquals(value, kind, NativeCore.bodyKind(value.toCharArray()))
                assertEquals(value, expected, AnalyzeUrl.formFields(value))
            }
        }
    }

    @Test
    fun ruleDataDistinguishesSourceAttributesFromMultipartFields() {
        for (json in listOf(
            """{"id":9223372036854775807,"url":"https://域名","arr":[null,false,{"key":"x"}]}""",
            """{id:1.0,b:-1.25,d:0.5,title:'雪',n:null}""", """{k:2,k:3}""",
            """{"file":"fileRequest","filename":"x.epub","flags":[3.0,2]}""", "{bad}"
        )) {
            val attributes = GSON.fromJsonObject<Map<String, Any>>(json).getOrNull()
            val form = GSON.fromJsonObject<HashMap<String, Any>>(json).getOrNull()
            assertEquals(json, attributes, NativeCore.ruleData(json.toCharArray(), false))
            assertEquals(json, form, NativeCore.ruleData(json.toCharArray(), true))
        }
    }

    @Test
    fun embeddedRulesPreserveCallbackOrderAndEmptyResultCursor() {
        val parts = listOf("😀", "{$.a}", "{$.empty}", "{$.missing}", "{$.a['}']}", "{$.a[{b:1}]}",
            "{$.x\\}y}", "{$.outer{$.a}}", "{$.bad", "{{a}}", "{{}}", "{{a{{b}}", "}}", "{{")
        val blocks = Regex("\\{\\{([\\s\\S]*?)}}")
        for (a in parts) for (b in parts) for (c in parts) {
            val input = a + b + c
            fun json(original: Boolean): Pair<String, List<String>> {
                val calls = mutableListOf<String>()
                fun resolve(path: String): String? {
                    calls.add(path)
                    return when (path) {
                        "$.empty" -> ""
                        "$.missing" -> null
                        else -> "[$path]"
                    }
                }
                val value = if (original) {
                    OriginalRuleAnalyzer(input, true).innerRule("{$.", fr = ::resolve)
                } else expandRule(input, true, ::resolve)
                return value to calls
            }
            assertEquals(input, json(true), json(false))
            val expected = blocks.replace(input) { if (it.groupValues[1].isEmpty()) "null" else "[${it.groupValues[1]}]" }
            val actual = expandRule(input, false) { if (it.isEmpty()) null else "[$it]" }
            assertEquals(input, expected, actual)
        }
    }

    @Test
    fun putRangesAndReplacementDelimitersFollowTheOriginalMatcher() {
        val pattern = java.util.regex.Pattern.compile("@put:(\\{[^}]+?\\})", java.util.regex.Pattern.CASE_INSENSITIVE)
        val samples = listOf("", "#", "##", "###", "#####", "######", "　甲😀 ", "\uD800",
            "\u00a0", "@PUT:{a:b}", "@put:{}", "@Put:{", "}", "@put:{nested:{a:1}}", "## \$1 ##")
        for (a in samples) for (b in samples) for (c in samples) {
            val input = a + b + c
            val matcher = pattern.matcher(input)
            val expected = buildList {
                while (matcher.find()) {
                    add(matcher.start())
                    add(matcher.end())
                }
            }
            val compiled = prepare(input)
            assertEquals(input, expected, compiled.puts.toList())
            val stripped = expected.chunked(2).fold(input) { text, (from, to) ->
                text.replace(input.substring(from, to), "")
            }
            assertEquals(input, stripped, compiled.text)
            val parts = input.split("##")
            val fields = checkNotNull(NativeCore.renderRule(
                input.toCharArray(), intArrayOf(0, 0, 0, input.length), false
            ) { error("literal") })
            assertEquals(input, parts.size > 3, fields.size == 4)
            assertEquals(input, listOf(parts.first().trim()) + parts.drop(1).take(2), fields.take(3))
            compiled.fixed?.let { cached ->
                val plain = stripped.split("##")
                assertEquals(input, plain.size > 3, cached.size == 4)
                assertEquals(input, listOf(plain.first().trim()) + plain.drop(1).take(2), cached.take(3))
            }
        }
    }

    @Test
    fun sourceOptionsStartAtTheFirstCommaFollowedByAnObject() {
        val separator = java.util.regex.Pattern.compile("\\s*,\\s*(?=\\{)")
        val parts = listOf("", "x", ",", "{", "  ", "\r\n", "\u000b", "　", "\u00a0", "\u0085", "😀", "\uD800",
            "http://x/a,b ", ", {bad", ",\t{}", "{a:1,b:2}", ",[1,2]")
        for (a in parts) for (b in parts) for (c in parts) {
            val url = a + b + c
            val match = separator.matcher(url)
            val expected = if (match.find()) url.take(match.start()) to url.substring(match.end()) else url to null
            assertEquals(url, expected, AnalyzeUrl.splitOptions(url))
        }
    }

    @Test
    fun sourcePageUrlUsesOriginalMatchesAndRepeatedReplacement() {
        val pattern = Regex("<(.*?)>")
        val parts = listOf("", "雪😀", "<>", "<a,b>", "<<", ">", "<a,\n", "<1,\t2 ,>", "<a,b>\u2028",
            "< \$1 ,\\ ,c>", "<,>", "<\ud800,b>", "<a\u000b,b>", "\u0085", " \u0000<　,b>")
        for (a in parts) for (b in parts) for (c in parts) for (page in listOf(1, 2, 3, 99)) {
            val input = a + b + c
            var expected = input
            for (match in pattern.findAll(input)) {
                val pages = match.groupValues[1].split(",")
                expected = expected.replace(match.value, pages[minOf(page, pages.size) - 1].trim { it <= ' ' })
            }
            assertEquals("$input page=$page", expected, resolvePage(input, page))
        }
        assertEquals(null, NativeCore.pageUrl("<a,b>".toCharArray(), 0, false))
        assertEquals("unclosed<", resolvePage("unclosed<", 0))
        assertTrue(runCatching { resolvePage("<a,b>", 0) }.exceptionOrNull() is IndexOutOfBoundsException)
    }

    @Test
    fun htmlFormattingMatchesOrderedJavaReplacements() {
        val pieces = listOf("", "甲😀", " ", "\u3000", "\u0085", "\u2028", "\n", " \n\r\n\t",
            "&nbsp;&nbsp;", "&ensp;&emsp;", "&thinsp;&zwnj;&zwj;", "\u2009\u200c\u200d",
            "<p>", "</pre>", "<h7>", "<br/>", "<!--x-->", "<!--", "-->", "<span title='t'>",
            "<img src='x'>", "</img>", "<IMG>", "<x/>")
        val original = OriginalHtmlFormatter()
        for (first in pieces) for (second in pieces) for (third in pieces) {
            val html = first + second + third
            for (keep in listOf(false, true)) {
                val expected = original.format(html, keep)
                val result = NativeCore.formatHtml(html.toCharArray(), keep, false, false)
                assertEquals("keep=$keep html=$html", expected, result?.concatToString())
                if (!keep) assertEquals(expected, HtmlFormatter.format(html))
            }
        }
        assertEquals("", HtmlFormatter.format(null))
        assertEquals("", HtmlFormatter.formatKeepImg(null))
        assertEquals("\uD800", HtmlFormatter.format("\uD800"))
        assertEquals("a<img alt='\uDC00'>b", HtmlFormatter.formatKeepImg("a<img alt='\uDC00'><b>b</b>"))
    }

    @Test
    fun htmlHeadingDigitsRespectThePlatformAndKeepUtf16Units() {
        val cases = listOf(
            "甲<hr/>乙</hr>丙", "<h２>甲</h２>尾", "甲<h٢>乙</h٢>", "甲<h𝟙>乙</h𝟙>丙",
            "<h²>甲</h²><hⅣ>乙</hⅣ>", "<h\u200D２>甲</h&zwj;２>尾",
            "a\uD800<b>雪</b>\uDC00", "<h\uD800>甲</h\uDC00>", "a<img src='\uD800'>b",
            "\u2007\uD800<h𝟙 x='\uDC00'>\u0085x\u2028", "<!--<h٢>-->乙<!--<img src='a'>-->",
            "甲<!---->乙<!--->丙", "a<imgX>雪</imgX><IMG src='a'>", "甲<h&thinsp;3>\uD800\u200D\uDC00尾"
        )
        for (unicode in listOf(false, true)) {
            val original = OriginalHtmlFormatter(unicode)
            for (keep in listOf(false, true)) for (html in cases) {
                val actual = NativeCore.formatHtml(html.toCharArray(), keep, unicode, unicode)
                assertEquals(
                    "unicode=$unicode keep=$keep html=$html",
                    original.format(html, keep), actual?.concatToString()
                )
            }
        }
    }

    @Test
    fun flagsForVolumesVipPaymentAndFeedRules() {
        val negative = Regex("(?i)^(false|no|not|0)$")
        val padding = listOf("", " ", "\t\n", "　", "\u0000", "\u0085", "\u00a0", "\u200b")
        for (default in listOf(false, true)) {
            assertEquals(default, (null as String?).isTrue(default))
            for (value in listOf("", "0", "00", "no", "Not", "nO", "faLsE", "falſe", "yes", "1", "null", "Null", "😀")) {
                for (left in padding) for (right in padding) {
                    val text = left + value + right
                    val expected = if (text.isBlank() || text == "null") default else !negative.matches(text.trim())
                    assertEquals(text, expected, NativeCore.ruleFlag(text.toCharArray(), default, negative.matches("falſe")))
                    assertEquals(text, expected, text.isTrue(default))
                }
            }
        }
    }

    @Test
    fun bookAndAuthorCreditsKeepCallerWhitespace() {
        val nameRegex = Regex("\\s+作\\s*者.*|\\s+\\S+\\s+著")
        val authorRegex = Regex("^\\s*作\\s*者[:：\\s]+|\\s+著")
        val parts = listOf("", " ", "　", "雪", "甲 著", "作者", " 作 者", "著", "😀", "\ud800",
            "\r\n", "\t", "\u000b", "\u000c", "\u2028", "\u0085", "\u00a0", "：", ":", " 作者：乙 著")
        for (a in parts) for (b in parts) for (c in parts) {
            val text = a + b + c
            for (author in listOf(false, true)) {
                val pattern = if (author) authorRegex else nameRegex
                val expected = text.replace(pattern, "")
                assertEquals(text, expected, AppPattern.stripCredit(text, author))
                for (unicode in listOf(false, true)) {
                    val reference = if (unicode) Regex("(?U)" + pattern.pattern) else pattern
                    val actual = NativeCore.stripCredit(text.toCharArray(), author, unicode, false)
                    assertEquals(text, text.replace(reference, ""), actual?.concatToString())
                }
            }
        }
    }

    @Test
    fun parserBranchesKeepEmptyElementGroupsAndDoNotReadAfterSuccess() {
        val doc = Jsoup.parse("<div><b>A</b><i>1</i><b>B</b><i>2</i><i>3</i></div>")
        val css = AnalyzeByJSoup(doc)
        assertEquals(listOf("A", "1", "B", "2"), css.getStringList("@CSS:u@text%%b@text%%i@text"))
        check(css.getElements("@CSS:u%%b%%i").isEmpty())
        assertEquals(listOf("A", "B"), css.getStringList("@CSS:b@text||no-attribute"))
        val xpath = AnalyzeByXPath(doc)
        assertEquals(listOf("A", "1", "B", "2"), xpath.getStringList("//b/text()%%//i/text()"))
        val json = AnalyzeByJSonPath("""{"a":["A","B"],"b":[1,2,3],"c":[]}""")
        assertEquals("A\nB", json.getString("$.a||$.b"))
        assertEquals("A\nB\n1\n2\n3", json.getString("$.a&&$.b"))
        assertEquals(listOf("A", "1", "B", "2"), json.getStringList("$.c%%$.a%%$.b"))
        assertEquals(listOf<Any>("A", 1, "B", 2), json.getList("$.a%%$.b"))
        assertEquals(listOf("a", "b"), branches("a&&b") { listOf(it) })
        val failure = runCatching { branches<String>("a||b") { error("read $it") } }.exceptionOrNull()
        check(failure is IllegalStateException && failure.message == "read a")
    }

    @Test
    fun regexStagesJoinEarlierMatchesAndPreserveUnmatchedCaptures() {
        val patterns = arrayOf("[a-z]+[0-9]", "([a-z])([0-9])(x)?")
        val data = "a1 b2"
        val first = listOf("a1", "a", "1", "")
        assertEquals(first, AnalyzeByRegex.getElement(data, patterns))
        assertEquals(listOf(first, listOf("b2", "b", "2", "")), AnalyzeByRegex.getElements(data, patterns))
        assertEquals(null, AnalyzeByRegex.getElement("none", patterns))
        assertEquals(emptyList<List<String>>(), AnalyzeByRegex.getElements("none", patterns))
    }

    @Test
    fun interleavedResultsStopAtTheFirstGroup() {
        for (a in 0..8) for (b in 0..8) for (c in 0..8) for (d in 0..8) {
            val lengths = intArrayOf(a, b, c, d)
            val groups = lengths.mapIndexed { i, size -> List(size) { j -> i to j } }
            val expected = arrayListOf<Pair<Int, Int>>()
            for (row in groups.first().indices) for (group in groups) {
                if (row < group.size) expected.add(group[row])
            }
            val actual = branches("0%%1%%2%%3", keepEmpty = true) { groups[it.toInt()] }
            assertEquals(expected, actual)
            val order = NativeCore.branches("0%%1%%2%%3".toCharArray(), false, false, true) { start, _ ->
                lengths[start / 3]
            }
            assertEquals(expected.flatMap { listOf(it.first, it.second) }, order?.toList())
        }
    }

    @Test
    fun selectorSlicesKeepFirstOccurrenceAndReverseRanges() {
        val parts = listOf("0", "1", "-1", "-3", "100", "-100", ":", "1:", ":-2", "2:0", "1:-1:2",
            "-1:0:3", "3:1:0", "-9:9:-2", "-9:9:-100", "-9:-8", "9:10", "1:2:100")
        val rules = listOf("tag.p.0:-1:1", "tag.p!1:3:-1", "tag.p[ ! -1, 3 : -2 : -10, 2 ]") + parts.flatMap { a ->
            parts.flatMap { b -> listOf("tag.p[$a,$b]", "tag.p[!$a,$b]") }
        }
        for (size in listOf(1, 2, 3, 5, 8, 11, 32)) {
            val root = Jsoup.parse((0 until size).joinToString("") { "<p>$it</p>" })
            for (rule in rules) {
                val selector = OriginalSelector()
                val expected = selector.getElementsSingle(root, rule).map { it.text().toInt() }
                val specs = checkNotNull(NativeCore.selectorSpecs(rule.toCharArray()))
                assertEquals(rule, selector.beforeRule, rule.take(specs[0]))
                assertEquals(rule, selector.split, specs[1].toChar())
                val indices = NativeCore.selectorIndexes(size, specs)
                assertEquals("$rule length $size", expected, indices?.toList())
                val actual = selectElements(root, rule)
                assertEquals("$rule length $size", expected, actual.map { it.text().toInt() })
            }
        }
    }

    @Test
    fun invalidAndUnindexedSelectorsMatchTheOriginal() {
        val suffixes = listOf("", " ", ".", "!", "0", "[", "]", "[]", "[-1:0]", "[!1:]", "[1:0:]",
            "[:0:2:3]", "[:::]", "[0,,2]", "[-]", "[!- 2,0]", "[0,1", ".0:1", ".1::2", ".1-2",
            "[-2147483648]", ".2147483648", ".2147483647", "[x=12]", "[x]", ".a", "[ ! 0 , -1:0 ]")
        for (count in listOf(0, 1, 4)) {
            val root = Jsoup.parse((0 until count).joinToString("") { "<p x=12>$it</p>" })
            for (prefix in listOf("", "tag.p", "p", "p.a", "😀")) for (suffix in suffixes) {
                val rule = prefix + suffix
                val expected = runCatching { OriginalSelector().getElementsSingle(root, rule).map { it.text() } }
                val actual = runCatching { selectElements(root, rule).map { it.text() } }
                assertEquals("$rule length $count", expected.exceptionOrNull()?.javaClass, actual.exceptionOrNull()?.javaClass)
                assertEquals("$rule length $count", expected.getOrNull(), actual.getOrNull())
            }
        }
    }

    @Test
    fun sourceParamsUseTheSameGroupsAndModeAsTheOriginalMatchers() {
        val eval = java.util.regex.Pattern.compile(
            "@get:\\{[^}]+?\\}|\\{\\{[\\w\\W]*?\\}\\}", java.util.regex.Pattern.CASE_INSENSITIVE)
        val capture = java.util.regex.Pattern.compile("\\$\\d{1,2}")
        val parts = listOf("", "x", "😀", "\ud800", "\u0000", "\n", "\$0", "\$1", "\$012", "\$99", "\$",
            "##", "###", "@get:{x}", "@GET:{}", "@gEt:{", "{{", "}}", "{{}}", "{{a\n\$1}}", "@get:{{n}}")
        for (a in parts) for (b in parts) for (c in parts) {
            val input = a + b + c
            val expected = arrayListOf(0)
            var start = 0
            fun literal(end: Int) {
                val matcher = capture.matcher(input.substring(start, end).substringBefore("##"))
                val offset = start
                while (matcher.find()) {
                    expected[0] = 1
                    if (start < offset + matcher.start()) expected.addAll(listOf(0, start, offset + matcher.start()))
                    start = offset + matcher.end()
                    expected.addAll(listOf(matcher.group().substring(1).toInt(), offset + matcher.start(), start))
                }
                if (start < end) expected.addAll(listOf(0, start, end))
            }
            val matcher = eval.matcher(input)
            while (matcher.find()) {
                if (start == 0 && !input.substring(0, matcher.start()).contains("##")) expected[0] = 1
                literal(matcher.start())
                if (matcher.group().startsWith("@")) {
                    expected.addAll(listOf(-2, matcher.start() + 6, matcher.end() - 1))
                } else {
                    val nested = matcher.group().drop(2).dropLast(2)
                    val kind = if (listOf("@", "$.", "$[", "//").any { nested.startsWith(it) }) -3 else -1
                    expected.addAll(listOf(kind, matcher.start() + 2, matcher.end() - 2))
                }
                start = matcher.end()
            }
            literal(input.length)
            assertEquals(input, expected, prepare(input).params.toList())
        }
    }

    @Test
    fun ruleSubstitutionsEvaluateRightToLeftAndPreserveUnboundCaptures() {
        val input = "\$0:\$1:\$2:\$99:@get:{key}{{@CSS:a}}{{$.b}}{{$[1]}}{{//x}}{{1}}"
        val calls = mutableListOf<Pair<Int, String>>()
        fun render(result: Any?) = prepare(input).renderRule(result) { kind, text ->
            calls.add(kind to text)
            calls.size.toString()
        }.single()
        assertEquals("\$0:雪😀:::654321", render(listOf("all", "雪😀", null)))
        assertEquals(listOf(-1 to "1", -3 to "//x", -3 to "$[1]", -3 to "$.b", -3 to "@CSS:a", -2 to "key"), calls)
        calls.clear()
        assertEquals("\$0:\$1:\$2:\$99:654321", render(null))
    }

    @Test
    fun replacementCanComeFromAScriptAndLiteralRulesReuseTheirFields() {
        val rule = prepare("a{{1}}")
        assertTrue(rule.fixed == null)
        assertEquals(listOf("a", "x", " y", ""), rule.renderRule(null) { _, _ -> "##x## y##" }.toList())
        val fixed = prepare(" a ## x ##")
        assertEquals(listOf("a", " x ", ""), fixed.renderRule(null) { _, _ -> error("literal") }.toList())
    }

    @Test
    fun sourceCapturesUseDeviceDigitsOnlyInLiteralSegments() {
        fun parse(input: String, unicode: Boolean = true) =
            prepare(input, unicode = unicode).params.toList()
        assertEquals(listOf(1, 12, 0, 3, 0, 3, 4), parse("\$１٢3"))
        assertEquals(listOf(0, 0, 0, 4), parse("\$１٢3", false))
        assertEquals(listOf(1, 0, 0, 4, -1, 6, 9, 3, 11, 13), parse("##\$１{{\$𝟙}}\$٣"))
        assertEquals(listOf(0, 0, 0, 2), parse("\$\uD801"))
        assertTrue(runCatching { parse("\$1𝟙") }.exceptionOrNull() is NumberFormatException)
    }

    @Test
    fun literalReplacementsKeepUtf16AndSkipOverlaps() {
        val parts = listOf("", "a", "aa", "aaa", "雪", "😀", "\ud83d", "\ude00", "\u0000", "\r\n", "\\", "\$1")
        for (from in parts) for (to in parts) {
            val rule = ReplaceRule(pattern = from, replacement = to, isRegex = false)
            for (a in parts) for (b in parts) {
                val text = a + b + a
                val expected = if (from.isEmpty()) text else text.replace(from, to)
                assertEquals(expected, rule.replaceLiteral(text))
                val result = NativeCore.replaceLiteral(text.toCharArray(), from.toCharArray(), to.toCharArray())
                assertEquals(expected, result?.concatToString())
                val first = when {
                    from.isEmpty() -> text
                    text.contains(from) -> to
                    else -> ""
                }
                val extracted = NativeCore.replaceLiteral(text.toCharArray(), from.toCharArray(), to.toCharArray(), true)
                assertEquals(first, extracted?.concatToString())
            }
        }
    }

    @Test
    fun explicitRulesAndDebugTargetPrecedence() {
        val tokens = listOf("", "@CSS:", "@cSs:", "@cſS:", "@@", "@xPaTh:", "@JSon:", "$.", "$[", "/", "//",
            " ", "中文", "😀", "\u0000", "\ud800", "http://", "HTTPS://", "++", "--", "::", "[::1]", "httpſ://")
        for (a in tokens) for (b in tokens) for (c in tokens) {
            val input = a + b + c
            val target = when {
                input.isAbsUrl() -> 1
                input.contains("::") -> 2
                input.startsWith("++") -> 3
                input.startsWith("--") -> 4
                else -> 0
            }
            assertEquals(input, target, debugTarget(input))
            for (json in listOf(false, true)) {
                val prefix = when {
                    input.startsWith("@CSS:", true) -> 1
                    input.startsWith("@@") -> 2
                    input.startsWith("@XPath:", true) -> 3
                    input.startsWith("@Json:", true) -> 4
                    json || input.startsWith("$.") || input.startsWith("$[") -> 5
                    input.startsWith("/") -> 6
                    else -> 0
                }
                val compiled = prepare(input, json)
                val skip = when (prefix) { 2 -> 2; 3 -> 7; 4 -> 6; else -> 0 }
                val mode = when (prefix) { 3, 6 -> Mode.XPath; 4, 5 -> Mode.Json; else -> Mode.Default }
                assertEquals(input, input.drop(skip), compiled.text)
                assertEquals(input, mode.ordinal, compiled.mode)
            }
        }
    }

    @Test
    fun discoveryCategoryBoundaries() {
        val parts = listOf("", "分类", "😀::url", "A::", "::", "X::::Y", "&", "a&b", "x::a::b", "IPv6::http://[::1]", "JS::{{a::b}}")
        for (a in parts) for (b in parts) for (sep in listOf("", "&&", "\n", "\r\n", "&&&&\n", "&&&")) {
            val rule = a + sep + b
            val expected = rule.split("(&&|\n)+".toRegex()).map {
                val fields = it.split("::")
                ExploreKind(fields.first(), fields.getOrNull(1))
            }
            assertNotNull(NativeCore.exploreRanges(rule.toCharArray()))
            assertEquals(rule, expected, parseExploreKinds(rule))
            val rss = rule.split("(&&|\n)+".toRegex()).map {
                ExploreKind(it.substringBefore("::"), if ("::" in it) it.substringAfter("::") else null)
            }
            assertNotNull(NativeCore.exploreRanges(rule.toCharArray(), true))
            assertEquals(rule, rss, parseExploreKinds(rule, rss = true))
        }
    }

    @Test
    fun lazyUnbalancedSelectorsPreserveTheOriginalErrorAndOperator() {
        val samples = listOf("😀x", "a[", "x((a)", "a[b]", "[&&]", "a('x||')", "@", "||", "%%", "&&", "x(\\)")
        for (code in listOf(false, true)) {
            for (ops in listOf(arrayOf("@"), arrayOf("&&", "||"), arrayOf("&&", "||", "%%"))) {
                for (a in samples) for (b in samples) for (c in samples) {
                    val input = a + b + c
                    val expected = runCatching { OriginalRuleAnalyzer(input, code).splitRule(*ops) }
                    val actual = runCatching { splitRule(input, ops.size, code).drop(1) }
                    assertEquals(input, expected.getOrNull(), actual.getOrNull())
                    assertEquals(input, expected.exceptionOrNull()?.message, actual.exceptionOrNull()?.message)
                }
            }
        }
    }

    @Test
    fun compareNativeAndOriginal() {
        val expressions = listOf(
            "div.title@text", "span[data='a||b']@text", "a:not([href='a@b'])",
            "😀正文", "li:matches(a&&b)", "a[b[c]]", "f(')')", "a(b(c))",
            "items[?(@.price<10 && @.valid)]", "h1", "", "span[title='%%']"
        )
        for (code in listOf(true, false)) {
            for (ops in listOf(arrayOf("@"), arrayOf("&&", "||"), arrayOf("&&", "||", "%%"))) {
                for (left in expressions) for (right in expressions) for (op in ops) {
                    val rule = left + op + right + ops.first() + "末"
                    val original = OriginalRuleAnalyzer(rule, code)
                    val native = splitRule(rule, ops.size, code)
                    assertEquals(rule, original.splitRule(*ops), native.drop(1))
                    assertEquals(rule, original.elementsType, native.first())
                }
            }
        }
    }
}
