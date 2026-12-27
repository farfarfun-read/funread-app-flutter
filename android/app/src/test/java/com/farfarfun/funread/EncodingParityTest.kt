package com.farfarfun.funread

import cn.hutool.core.util.HexUtil
import cn.hutool.core.codec.PercentCodec
import cn.hutool.core.net.URLEncodeUtil
import com.farfarfun.funread.utils.queryFields
import com.farfarfun.funread.utils.encodeQueryText
import cn.hutool.core.net.RFC3986
import com.farfarfun.funread.api.RowReference
import com.farfarfun.funread.api.epubImageLinks
import com.farfarfun.funread.api.forEachExportImage
import com.farfarfun.funread.api.chapterResource
import com.farfarfun.funread.api.publicResource
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.constant.AppPattern.FileKind
import com.farfarfun.funread.help.JsExtensions
import com.farfarfun.funread.utils.EncoderUtils
import com.farfarfun.funread.utils.NetworkUtils
import com.farfarfun.funread.utils.legacyBaseUrl
import com.farfarfun.funread.utils.legacyEncodedForm
import com.farfarfun.funread.utils.legacyEncodedQuery
import com.farfarfun.funread.utils.isAbsUrl
import com.farfarfun.funread.utils.dataPayload
import com.farfarfun.funread.utils.isDataUrl
import java.net.URL
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.analyzeRule.encodeSourceParams
import com.farfarfun.funread.model.analyzeRule.resolvedRuleUrls
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.ui.file.pickerActions
import com.farfarfun.funread.ui.file.typesOfExtensions
import java.net.URLEncoder
import java.net.URLDecoder
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class EncodingParityTest {
    private val js = object : JsExtensions {
        override fun getSource() = null
    }

    @Test
    fun fileModesAndMimeOverridesMatchOriginalPicker() {
        val modes = mapOf(
            HandleFileContract.DIR to intArrayOf(0, 10, 112),
            HandleFileContract.DIR_SYS to intArrayOf(0, 112),
            HandleFileContract.FILE to intArrayOf(1, 11),
            HandleFileContract.EXPORT to intArrayOf(111, 0, 10, 112),
            HandleFileContract.IMAGE to intArrayOf(4, 1, 11),
            -1 to intArrayOf()
        )
        modes.forEach { (mode, actions) ->
            assertArrayEquals(actions, pickerActions(mode))
            assertArrayEquals(actions, NativeCore.pickerActions(mode))
        }
        val values = listOf("*", "txt", "xml", "TXT", "json", "", "中文", "jpg")
        val mime = mapOf("json" to "application/json", "jpg" to "image/jpeg")
        for (first in values) for (second in values) for (third in values) {
            val extensions = arrayOf(first, second, third)
            val expected = extensions.mapTo(hashSetOf()) {
                when (it) {
                    "*" -> "*/*"
                    "txt", "xml" -> "text/*"
                    else -> mime[it] ?: "application/octet-stream"
                }
            }
            assertArrayEquals(expected.toTypedArray(), typesOfExtensions(extensions) { mime[it] })
        }
        assertEquals("*/*", typesOfExtensions(null) { error(it) }.single())
        assertEquals("*/*", typesOfExtensions(emptyArray()) { error(it) }.single())
    }

    @Test
    fun localAndRemoteImportFiltersMatchTheOriginalRegexes() {
        val bookFileRegex = Regex(".*\\.(txt|epub|umd|pdf|mobi|azw3|azw)", RegexOption.IGNORE_CASE)
        val archiveFileRegex = Regex(".*\\.(zip|rar|7z)$", RegexOption.IGNORE_CASE)
        val stems = listOf("", "file", "a.b", "a.zip/", "甲😀", "a\nb", "a\u000bb", "a\u000cb", "a\u2028b", "\ud800")
        val extensions = listOf("txt", "epub", "umd", "pdf", "mobi", "azw3", "azw", "zip", "rar", "7z",
            "zİp", "mobı", "cbz", "azw4", "")
        for (stem in stems) for (ext in extensions) for (suffix in listOf("", ".", " ", "\n", "?x", ".zip")) {
            for (ending in listOf(ext, ext.uppercase(), ext.replaceFirstChar { it.uppercase() })) {
                val name = "$stem.$ending$suffix"
                val expected = when {
                    bookFileRegex.matches(name) -> FileKind.BOOK
                    archiveFileRegex.matches(name) -> FileKind.ARCHIVE
                    else -> FileKind.UNKNOWN
                }
                assertEquals(name, expected, AppPattern.fileKind(name))
                assertEquals(name, expected.ordinal, NativeCore.importFileKind(name.toCharArray(), false, true))
            }
        }
    }

    @Test
    fun sharedTextUsesTheOriginalWhitespaceAndLowercasePrefixRules() {
        val parts = listOf("http", "httpx", "https://ci.invalid", "HTTP://ci.invalid", "😀http", "http\uD800", "")
        val pattern = Regex("http.+")
        for (unicode in listOf(false, true)) {
            val spaces = Regex(if (unicode) "(?U)\\s" else "\\s")
            for (a in parts) for (b in parts) for (separator in listOf("", " ", "\n", "\t", "\u0085", "　", "\u2028", "\u00a0")) {
                val text = a + separator + b
                assertEquals(text, text.split(spaces).any(pattern::matches),
                    NativeCore.shareHasLink(text.toCharArray(), unicode))
            }
        }
    }

    @Test
    fun exportProcessesImagesInOriginalLineOrderAndPreservesNewlines() {
        val rows = listOf("", "\r\n", "😀<img src='a'> x a <img src='b'>", "<img src='a'> a",
            "a", "\uD800<img data-src=\"a\">", "<img\nsrc='a'>", "<img src='a'>\n", "<img src='a'>\r\nb")
        for (first in rows) for (last in rows) {
            val input = "$first\n$last"
            val images = mutableListOf<Pair<Int, String>>()
            val expected = buildString {
                input.split('\n').forEachIndexed { index, raw ->
                    var line = raw
                    for (image in AppPattern.images(raw)) {
                        images.add(index to image.src)
                        line = line.replace(image.src, "../Images/" + image.src)
                    }
                    appendLine(line)
                }
            }
            val actual = mutableListOf<Pair<Int, String>>()
            input.forEachExportImage { line, _, _, src -> actual.add(line to src) }
            assertEquals(images, actual)
            assertEquals(expected, input.epubImageLinks { it to "Images/$it" })
        }
        for (written in 0..19) {
            val expected = (101 * (7 + 13 * (1.0 + written / 19.0) / 2) / 20).toInt()
            assertEquals(expected, NativeCore.exportProgress(101, 20, 7, 13, 19, written))
        }
    }

    @Test
    fun epubChapterAndFrontMatterMatchOriginalBytes() {
        val headings = listOf("", "🔒Chapter", "\uD800", "Part  3 / 雪😀", "卷　壹", "a\tb c", "</span>", "{content}")
        val pieces = listOf("", "　", "甲😀", " \t", " \r\n雪", "<IMG src='a'>", "<img x/>", "a<img x>",
            "<img>", "<img  >", "\n\n", "<img\tx>\r\n", "{name}", "{intro}")
        val chapter = "{title}\n{ori_title}<body>{content}</body>{title}"
        val front = "{name}:{author}:{kind}:{wordCount}:{intro}"
        val path = "Text/1.html"
        fun render(template: String, vararg fields: String) = NativeCore.epubHtml(
            template.toCharArray(), Array(fields.size) { fields[it].toCharArray() }, false
        )
        val image = Regex("(?i)^<img\\s([^>]+)/?>$")
        fun paragraphs(text: String) = text.split(Regex("\\r?\\n")).joinToString("") {
            val line = it.replace(Regex("^\\s+|\\s+$"), "")
            when {
                line.isEmpty() -> ""
                image.matches(line) -> image.replace(line, "<div class=\"duokan-image-single\"><img class=\"picture-80\" $1/></div>")
                else -> "<p>$line</p>"
            }
        }
        for (heading in headings) for (a in pieces) for (b in pieces) {
            val text = a + b
            val original = heading.replace("🔒", "")
            val split = original.replaceFirst(Regex("\\s+"), "</span><br />")
            val title = if ("</span>" in split) "<span class=\"chapter-sequence-number\">" + split else split
            val expected = chapter.replace("{title}", title).replace("{ori_title}", original)
                .replace("{content}", paragraphs(text))
            assertArrayEquals(expected.toByteArray(), chapterResource(heading, text, chapter, path).data)
            val cover = front.replace("{name}", heading).replace("{author}", "作者").replace("{kind}", "")
                .replace("{wordCount}", "23").replace("{intro}", paragraphs(text))
            assertArrayEquals(cover.toByteArray(), publicResource(heading, "作者", text, null, "23", front, path).data)
        }
        assertEquals(null, render(chapter, "missing content"))
    }

    @Test
    fun jsUrlOnlyDecodesValuesAndLastDuplicateWins() {
        val values = listOf("", "雪😀", "a+b", "%2b", "%00", "%E9%9b%AA", "x=y=", "%2520", "x;y", "%26")
        for (key in values) for (first in values) for (last in values) {
            val query = "&&bare&$key=$first&$key=$last&"
            val expected = query.split('&').mapNotNull {
                val pair = it.split("=", limit = 2)
                if (pair.size == 2) pair[0] to URLDecoder.decode(pair[1], "utf-8") else null
            }
            val fields = expected.flatMap { listOf(it.first, it.second) }.toTypedArray()
            assertArrayEquals(query, fields, queryFields(query))
            assertEquals(query, expected.toMap(), js.toURL("item?$query#end", "https://example.invalid/").searchParams)
        }
        for (value in listOf("%", "%1", "%zz", "%ff", "%ed%a0%80", "\uD800", "\uD800%2B", "%+1", "%１a")) {
            val expected = runCatching { URLDecoder.decode(value, "utf-8") }
            val actual = runCatching { queryFields("ok=%2b&k=$value&after=yes").toList() }
            assertEquals(value, expected.exceptionOrNull()?.javaClass, actual.exceptionOrNull()?.javaClass)
            if (expected.isSuccess) {
                assertEquals(value, listOf("ok", "+", "k", expected.getOrThrow(), "after", "yes"), actual.getOrThrow())
            }
        }
        val large = (1..4096).joinToString("&") { "x=$it" }
        assertEquals(mapOf("x" to "4096"), js.toURL("https://example.invalid/?$large").searchParams)
    }

    @Test
    fun escapeCoversAllUtf16Units() {
        val input = CharArray(65536) { it.toChar() }
        val expected = buildString {
            for (unit in input) {
                when (unit) {
                    in 'a'..'z', in 'A'..'Z', in '0'..'9' -> append(unit)
                    else -> append(if (unit.code < 256) "%" else "%u").append(unit.code.toString(16).padStart(2, '0'))
                }
            }
        }
        assertArrayEquals(expected.toByteArray(), NativeCore.escape(input))
        assertEquals(expected, EncoderUtils.escape(input.concatToString()))
    }

    @Test
    fun ruleUrlListsDeduplicateAfterResolutionInFirstSeenOrder() {
        val values = listOf(" next ", "./next", "https://example.invalid/toc/next", "//example.invalid/toc/next",
            "javascript:skip()", " ", null, 12, "Aa", "BB", "\uD800", "\uD801", "雪😀", "a\u0000b", "data:;base64,") +
            List(4096) { "page/" + it % 1023 }
        for (base in listOf(null, URL("https://example.invalid/toc/start"))) {
            val expected = ArrayList<String>()
            for (raw in values) {
                val url = NetworkUtils.getAbsoluteURL(base, raw.toString())
                if (url.isNotEmpty() && url !in expected) expected.add(url)
            }
            assertEquals(expected, resolvedRuleUrls(base, values))
            assertEquals(emptyList<String>(), resolvedRuleUrls(base, emptyList<String>()))
        }
    }

    @Test
    fun ruleLinksPreserveDataUrisScriptHandlingAndRelativeResolution() {
        val base = URL("https://example.invalid/path/start")
        val dataUri = Regex("^data:.*?;base64,(.*)")
        val prefixes = listOf("", "http://", "hTTps://", "httpſ://", "javascript", "Javascript:", "data:", "DATA:")
        val bodies = listOf("", "雪😀", "\uD800", ";base64,", "a;base64,abc", ";BASE64,abc", "../other", "//host")
        for (prefix in prefixes) for (body in bodies) for (line in listOf("", "\n", "\r", "\u0085", "\u2028", "\u2029")) {
            val link = prefix + body + line + "x"
            assertEquals(link, dataUri.matches(link), link.isDataUrl())
            assertEquals(link, dataUri.find(link)?.groupValues?.get(1), dataPayload(link))
            val kind = when {
                link.isAbsUrl() || link.isDataUrl() -> 1
                link.startsWith("javascript") -> 2
                else -> 0
            }
            assertEquals(link, kind, NativeCore.linkKind(link.toCharArray(), false))
            val padded = "\u3000$link\u00a0"
            assertEquals(link.trim(), NetworkUtils.getAbsoluteURL(null as URL?, padded))
            val expected = when (kind) {
                1 -> link
                2 -> ""
                else -> URL(base, padded).toString()
            }
            assertEquals(link, expected, NetworkUtils.getAbsoluteURL(base, padded))
        }
    }

    @Test
    fun sourceUrlAndAlreadyEncodedInputsMatchJava() {
        val values = listOf("", "x", "abcd", "雪", "😀", "\uD800", "a:88", "[::1]", "a/b", "/q=x", "?a=b")
        for (scheme in listOf("", "http://", "HTTPS://", "hTtPſ://", "//", "file://", "https:/")) {
            for (host in values) for (suffix in values) {
                val url = scheme + host + suffix
                assertEquals(url, legacyBaseUrl(url), NetworkUtils.getBaseUrl(url))
            }
        }
        fun check(value: String) {
            assertEquals(value, legacyEncodedForm(value), RowReference.isEncoded(value.toCharArray(), false))
            assertEquals(value, legacyEncodedQuery(value), RowReference.isEncoded(value.toCharArray(), true))
        }
        for (unit in 0..65535) check(unit.toChar().toString())
        val pieces = values + listOf("%", "%2", "%ae", "%G0", "%3b%00", "%f", "1+", "?", "#")
        for (a in pieces) for (b in pieces) for (c in pieces) check(a + b + c)
    }

    @Test
    fun bookSourceQueryMatchesHutool() {
        val codec = RFC3986.UNRESERVED.orNew(PercentCodec.of("!$%&()*+,/:;=?@[\\]^`{|}"))
        val parts = listOf("", "雪", "😀", "𠮷", "\ud800", "\udc00", "a\ud800a", "%", "%2f", "a b+", "x=YQ==", "#'<>", "\u0000", "&", "~")
        fun checkQuery(query: String) {
            val expected = if (legacyEncodedQuery(query)) query else codec.encode(query, Charsets.UTF_8)
            assertEquals(query, expected, encodeSourceParams(query, null, query = true))
            assertEquals(query, URLEncodeUtil.encodeQuery(query), query.encodeQueryText(epub = true))
        }
        for (first in parts) for (second in parts) for (third in parts) checkQuery(first + second + third)
        for (char in 0..255) checkQuery("q=" + char.toChar())
    }

    @Test
    fun bookSourceFormFields() {
        val values = listOf("", " ", "😀雪", "abc", "*-._", "=", "==", "a+b", "%", "%2F", "%ff", "x y", "&")
        for (key in values) for (value in values) for (tail in values) {
            val input = "&&$key=$value&&$tail&"
            for (mode in listOf(NativeCore.FORM_FIELDS, NativeCore.FORM_FIELDS_UTF8)) {
                val expected = buildString {
                    for (pair in input.split('&')) {
                        if (isNotEmpty()) append('&')
                        append(pair.split('=', limit = 2).joinToString("=") { field ->
                            if (mode == NativeCore.FORM_FIELDS && legacyEncodedForm(field)) field
                            else URLEncoder.encode(field, "UTF-8")
                        })
                    }
                }
                val result = NativeCore.convert(input.toByteArray(), mode)
                assertEquals("$input mode=$mode", expected, result?.toString(Charsets.US_ASCII))
            }
        }
    }

    @Test
    fun sourceParamsKeepLegacyCharsetAndEscapeFieldBoundaries() {
        val parts = listOf("", "&", "=", "=YQ==", "a=b=c", "k=", "a b+%", "%2F", "雪😀", "\uD800", "\u0000")
        val samples = parts + parts.flatMap { left -> parts.map { right -> "&&$left&&$right&" } } +
            (1..4096).joinToString("&") { "a" }
        for (params in samples) {
            for (encoding in listOf(null, "", "UTF8", "escape", "GBK", "UTF-16", "ISO-8859-1")) {
                val expected = buildString {
                    for (pair in params.split('&')) {
                        if (isNotEmpty()) append('&')
                        append(pair.split('=', limit = 2).joinToString("=") { field ->
                            when {
                                encoding == "escape" -> EncoderUtils.escape(field)
                                encoding.isNullOrEmpty() && legacyEncodedForm(field) -> field
                                else -> URLEncoder.encode(field, encoding.orEmpty().ifEmpty { "UTF-8" })
                            }
                        })
                    }
                }
                assertEquals("$encoding $params", expected, encodeSourceParams(params, encoding, query = false))
                if (encoding == "escape") {
                    assertEquals(params, expected, encodeSourceParams(params, encoding, query = true))
                }
            }
        }
        val queries = samples + listOf("&&k=中文&k=YQ==&a+b=%2f&", "文+a=字&第二", "\ud83d+\ude00", "日本&語%+雪")
        val codec = RFC3986.UNRESERVED.orNew(PercentCodec.of("!$%&()*+,/:;=?@[\\]^`{|}"))
        for (encoding in listOf("GBK", "UTF-16", "ISO-8859-1", "ISO-2022-JP")) for (query in queries) {
            assertEquals("$encoding $query", codec.encode(query, charset(encoding)), encodeSourceParams(query, encoding, query = true))
        }
        assertTrue(runCatching { encodeSourceParams("k=a", "invalid-charset", query = false) }
            .exceptionOrNull() is java.nio.charset.UnsupportedCharsetException)
    }

    @Test
    fun base64TextAndFlagOverloadsKeepTheirDistinctDecoders() {
        val parts = listOf("", "Y", "Q", "==", "=", "/", "+", "-", "_", "雪", " ", "\n", "?", "8", "YQ==")
        for (a in parts) for (b in parts) for (c in parts) {
            val input = a + b + c
            val bytes = cn.hutool.core.codec.Base64.decode(input)
            assertEquals(input, bytes.toString(Charsets.UTF_8), js.base64Decode(input))
            assertEquals(input, bytes.toString(charset("GBK")), js.base64Decode(input, "GBK"))
        }
        for (unit in 0..127) {
            val input = "Y${unit.toChar()}Q=="
            val expected = runCatching { cn.hutool.core.codec.Base64.decodeStr(input) }
            val actual = runCatching { js.base64Decode(input) }
            assertEquals(input, expected.exceptionOrNull()?.javaClass, actual.exceptionOrNull()?.javaClass)
            assertEquals(input, expected.getOrNull(), actual.getOrNull())
        }
        for (input in listOf("YQ=", "AA=A", "YQ==abc", "x", "YQ===")) {
            val error = runCatching { EncoderUtils.base64DecodeToByteArray(input) }.exceptionOrNull()
            assertTrue(input, error is IllegalArgumentException)
            assertEquals("bad base-64", error?.message)
        }
        assertArrayEquals(byteArrayOf(97), EncoderUtils.base64DecodeToByteArray("!Y雪R=="))
        assertArrayEquals(byteArrayOf(-5, -1), EncoderUtils.base64DecodeToByteArray("-_8", 8))
        assertArrayEquals(byteArrayOf(), EncoderUtils.base64DecodeToByteArray("-_"))
        assertEquals(null, NativeCore.convert("Y!R==".toByteArray(), NativeCore.BASE64_ARTWORK))
    }

    @Test
    fun base64LineBreaksAndPadding() {
        for (flags in 0..31) {
            val base = if (flags and 8 != 0) java.util.Base64.getUrlEncoder() else java.util.Base64.getEncoder()
            val encoder = if (flags and 1 != 0) base.withoutPadding() else base
            val line = if (flags and 4 != 0) "\r\n" else "\n"
            for (size in listOf(0, 1, 2, 3, 55, 56, 57, 58, 114, 115, 256)) {
                val bytes = ByteArray(size) { (255 - it).toByte() }
                val raw = encoder.encodeToString(bytes)
                val expected = if (flags and 2 != 0 || size == 0) raw else raw.chunked(76).joinToString(line) + line
                assertEquals(expected, EncoderUtils.base64Encode(bytes, flags))
                assertArrayEquals(bytes, EncoderUtils.base64DecodeToByteArray(expected, flags))
            }
        }
    }

    @Test
    fun compareWithJavaAndHutool() {
        val inputs = listOf(
            "", " ", "+-*/_~:.%", "😀中文", "\u0000\n", "\uD800", "\uDFFF",
            (0..255).map { it.toChar() }.joinToString("")
        )
        for (input in inputs) {
            assertEquals(URLEncoder.encode(input, "UTF-8"), js.encodeURI(input))
            for (enc in listOf("utf-8", "GBK", "UTF-16")) {
                assertEquals(URLEncoder.encode(input, enc), js.encodeURI(input, enc))
            }
            val hex = HexUtil.encodeHexStr(input)
            assertEquals(hex, js.hexEncodeToString(input))
            assertArrayEquals(HexUtil.decodeHex(hex), js.hexDecodeToByteArray(hex))
            assertEquals(HexUtil.decodeHexStr(hex), js.hexDecodeToString(hex))
        }
        assertEquals("", js.encodeURI("x", "invalid-charset"))
        for (hex in listOf("", " ", "\t\n", "F", "abc", "00 Fe", "ZZ", "ＦＦ", "fF", "ff00", "00a$", "１Ａ ٢", "\u2800ａ０\u3164", "\u180e\u202A", "\u0000A\uFEFFf", "\u0085", "\ud800", "𝟙")) {
            val bytes = runCatching { HexUtil.decodeHex(hex) }
            val decoded = runCatching { js.hexDecodeToByteArray(hex) }
            assertEquals(hex, bytes.exceptionOrNull()?.javaClass, decoded.exceptionOrNull()?.javaClass)
            assertEquals(hex, bytes.exceptionOrNull()?.message, decoded.exceptionOrNull()?.message)
            assertArrayEquals(hex, bytes.getOrNull(), decoded.getOrNull())
            val expected = runCatching { HexUtil.decodeHexStr(hex) }
            val actual = runCatching { js.hexDecodeToString(hex) }
            assertEquals(hex, expected.exceptionOrNull()?.javaClass, actual.exceptionOrNull()?.javaClass)
            assertEquals(hex, expected.getOrNull(), actual.getOrNull())
        }
    }
}
