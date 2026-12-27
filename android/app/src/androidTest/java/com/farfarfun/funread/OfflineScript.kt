package com.farfarfun.funread

import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.model.Debug
import java.util.UUID
import com.farfarfun.funread.help.JsExtensions
import com.farfarfun.funread.help.RuleComplete
import com.farfarfun.funread.model.analyzeRule.AnalyzeRule
import com.farfarfun.funread.utils.EncoderUtils
import android.util.Base64
import android.os.SystemClock
import android.widget.TextView
import android.widget.Toast
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.ui.about.AboutActivity
import com.script.rhino.runScriptWithContext
import kotlin.coroutines.EmptyCoroutineContext
import cn.hutool.core.util.HexUtil
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import java.security.KeyFactory
import java.security.spec.PKCS8EncodedKeySpec
import java.security.spec.X509EncodedKeySpec

@Suppress("DEPRECATION")
internal fun toastFixture() {
    val source = BookSource(bookSourceName = "CI 雪", bookSourceUrl = "https://ci.invalid/toast")
    val scoped = AnalyzeRule(source = source)
    val plain = AnalyzeRule()
    // Read the same custom Toast on the unmodified APK and the hybrid APK.
    val field = Class.forName("com.farfarfun.funread.utils.ToastUtilsKt")
        .getDeclaredField("toast").apply { isAccessible = true }
    ActivityScenario.launch(AboutActivity::class.java).use { scenario ->
        expectVisible("GPL-3.0")
        fun verify(expected: String, duration: Int, invoke: () -> Unit) {
            runScriptWithContext(EmptyCoroutineContext) { invoke() }
            val end = SystemClock.elapsedRealtime() + 5000
            var shown = false
            while (!shown && SystemClock.elapsedRealtime() < end) {
                scenario.onActivity {
                    val toast = field.get(null) as? Toast ?: return@onActivity
                    val text = toast.view?.findViewById<TextView>(R.id.tv_text)
                    if (text?.isShown == true && text.text.toString() == expected) {
                        check(toast.duration == duration)
                        shown = true
                    }
                }
                if (!shown) SystemClock.sleep(50)
            }
            check(shown) { "Missing toast: $expected" }
        }
        try {
            verify("null: null", Toast.LENGTH_SHORT) { plain.toast(null) }
            verify("CI 雪: 长提示😀", Toast.LENGTH_LONG) { scoped.longToast("长提示😀") }
            verify("CI 雪: 短提示", Toast.LENGTH_SHORT) { scoped.evalJS("java.toast(result)", "短提示") }
            verify("null: 长提示", Toast.LENGTH_LONG) { plain.evalJS("java.longToast(result)", "长提示") }
        } finally {
            scenario.onActivity { (field.get(null) as? Toast)?.cancel() }
        }
    }
}

@Suppress("DEPRECATION")
internal fun offlineScript(): String = buildString {
    // Use the target APK's implementation, including its own desugared default methods.
    val js: JsExtensions = BookSource()
    fun record(method: String, action: () -> Any?) {
        val output = runCatching { action() }.fold(
            onSuccess = { value ->
                when (value) {
                    is ByteArray -> value.contentToString()
                    is String -> value.toCharArray().joinToString(",") { it.code.toString() }
                    else -> value.toString()
                }
            },
            onFailure = {
                if (it !is Exception) throw it
                "throws ${it.javaClass.name}: ${it.message}"
            }
        )
        appendLine("$method=$output")
    }
    val cache = com.farfarfun.funread.help.CacheManager
    val cacheKey = "ci/script-cache/雪😀"
    check(cache.getByteArray(cacheKey) == null)
    try {
        cache.putFile(cacheKey, "雪\n😀", 120)
        record("cache.text") { cache.getFile(cacheKey) }
        cache.put(cacheKey, byteArrayOf(0, -1, 1), 0)
        record("cache.bytes") { cache.getByteArray(cacheKey) }
        cache.put(cacheKey, byteArrayOf(9), -1)
        record("cache.expired") { cache.getByteArray(cacheKey) }
        cache.putFile(cacheKey, "delete", 0)
    } finally {
        cache.delete(cacheKey)
    }
    check(cache.getFile(cacheKey) == null)
    val detect = com.farfarfun.funread.utils.EncodingDetect
    for (encoding in listOf("UTF-8", "UTF-16LE", "UTF-16BE", "GB18030", "Big5", "Shift_JIS", "EUC-KR", "windows-1251")) {
        val sample = "第一章 一个人的世界，這是一個故事。日本語の小説を読む 한글 Привет мир".repeat(5).toByteArray(charset(encoding))
        for (length in listOf(0, 1, 4, 13, 29, sample.size - 1, sample.size)) {
            record("detect($encoding,$length)") { detect.getEncode(sample.copyOf(length)) }
        }
    }
    val detectionRandom = kotlin.random.Random(131)
    repeat(80) { n ->
        val sample = detectionRandom.nextBytes(n)
        record("detect($n)") { detect.getEncode(sample) }
    }
    for (text in listOf("", " +~%&*/", "书😀", "\uD800", "\uDFFF", "\u0000\n",
        (0..255).map { it.toChar() }.joinToString(""))) {
        record("encodeURI") { js.encodeURI(text) }
        record("escape") { EncoderUtils.escape(text) }
        record("strToBytes") { js.strToBytes(text) }
        record("bytesToStr") { js.bytesToStr(text.toByteArray()) }
        record("md5Encode") { js.md5Encode(text) }
        record("md5Encode16") { js.md5Encode16(text) }
        for (charset in listOf("utf-8", "GBK", "UTF-16", "invalid-charset")) {
            record("encodeURI($charset)") { js.encodeURI(text, charset) }
            record("strToBytes($charset)") { js.strToBytes(text, charset) }
            record("bytesToStr($charset)") { js.bytesToStr(text.toByteArray(), charset) }
        }
        record("hexEncodeToString") { js.hexEncodeToString(text) }
    }
    for (field in listOf(null, "", "a", "a@text||img&&p", "img.cover-1", "img.书", "img[@id]",
        "//a%%img", "@Xpath://img//text()", "a,{}##tail", "a##x##b", "a@js:x", "a\n", "\uD800")) {
        for (previous in listOf(null, "$.list")) for (kind in 1..3) {
            record("autoComplete($kind,$previous)") { RuleComplete.autoComplete(field, previous, kind) }
        }
    }
    val analyzer = AnalyzeRule()
    val base = "https://books.invalid:8080/path/to/book"
    for (query in listOf("", "?", "?x&=two&x=one=more#chapter", "?k=%E9%9B%AA+%2b&%61=%26",
        "?q=first&q=last", "?emoji=😀&k=雪", "?k=%", "?k=%ff", "?k=%ed%a0%80")) {
        record("toURL") {
            val url = js.toURL(base + query)
            listOf(url.host, url.origin, url.pathname, url.searchParams).toString()
        }
        record("toURL(relative)") {
            val url = js.toURL("../item$query", base)
            listOf(url.host, url.origin, url.pathname, url.searchParams).toString()
        }
    }
    val script = """java.toURL("../page?q=one&q=%E9%9B%AA+%2B", "$base").searchParams.get("q")"""
    record("rhino.toURL") { analyzer.evalJS(script).toString() }
    val value = "雪😀 +/="
    for (call in listOf(
        "encodeURI(result)", "encodeURI(result, 'GBK')", "bytesToStr(java.strToBytes(result))",
        "bytesToStr(java.strToBytes(result, 'utf-8'), 'utf-8')",
        "hexEncodeToString(result)", "hexDecodeToString(java.hexEncodeToString(result))",
        "bytesToStr(java.hexDecodeToByteArray(java.hexEncodeToString(result)))",
        "base64Encode(result)", "base64Encode(result, 10)", "base64Decode(java.base64Encode(result))",
        "base64Decode(java.base64Encode(result), 'utf-8')", "base64Decode(java.base64Encode(result, 10), 10)",
        "bytesToStr(java.base64DecodeToByteArray(java.base64Encode(result)))",
        "bytesToStr(java.base64DecodeToByteArray(java.base64Encode(result, 10), 10))",
        "toURL('https://example.invalid/dir?k=1').pathname", "md5Encode(result)", "md5Encode16(result)",
        "htmlFormat('<p>雪</p>')", "toNumChapter('第一百二十章')", "s2t('书')", "t2s('書')",
        "timeFormat(1700000000000)", "timeFormatUTC(-1, 'yyyy-MM-dd HH:mm:ss Z', 28800000)",
        "digestHex(result, 'SHA-256')", "digestBase64Str(result, 'SHA-256')",
        "HMacHex(result, 'HmacSHA256', 'sample')", "HMacBase64(result, 'HmacSHA256', 'sample')"
    )) record("rhino.$call") { analyzer.evalJS("java.$call", value).toString() }
    for (text in listOf("", "雪😀", "繁體與简体", "第十章 尾", "第００３节", "<p>段</p><img src='1'>")) {
        record("htmlFormat") { js.htmlFormat(text) }
        record("toNumChapter") { js.toNumChapter(text) }
        record("t2s") { js.t2s(text) }
        record("s2t") { js.s2t(text) }
    }
    for (text in listOf("槃 機車 離線 純文字檔案 奇幻魔法Melody 書 𠗣", "干杯 干部 发型 发现 㓆")) {
        record("rhino.t2s.words") { analyzer.evalJS("java.t2s(result)", text).toString() }
        record("rhino.s2t.words") { analyzer.evalJS("java.s2t(result)", text).toString() }
    }
    record("toNumChapter(null)") { js.toNumChapter(null) }
    for (title in listOf("第章", "第章第十章", "序😀第－００３章 续", "第\n第七章", "第章章",
        "第 章", "第١章", "第١\u00a0２章", "第𝟙章", "第1\u000b２章第三章", "第1\u000c２章",
        "第－٢章", "第一千二章", "第１　２章", "第2147483648章", "第十章第十一章")) {
        record("toNumChapter(title)") { js.toNumChapter(title) }
        record("rhino.toNumChapter(title)") { analyzer.evalJS("java.toNumChapter(result)", title).toString() }
    }
    for (stamp in listOf(-1L, 0L, 1700000000000L, 2147483648000L)) {
        record("timeFormat") { js.timeFormat(stamp) }
        for (zone in listOf(-19800000, 0, 28800000)) {
            record("timeFormatUTC($zone)") { js.timeFormatUTC(stamp, "yyyy-MM-dd HH:mm:ss.SSS Z", zone) }
        }
    }
    record("timeFormatUTC(error)") { js.timeFormatUTC(0L, "'", 0) }
    for (flags in 0..15) {
        val text = "序章😀".repeat(7)
        val encoded = checkNotNull(js.base64Encode(text, flags))
        record("base64Encode($flags)") { encoded }
        record("base64Decode($flags)") { js.base64Decode(encoded, flags) }
        record("base64DecodeToByteArray($flags)") { js.base64DecodeToByteArray(encoded, flags) }
    }
    record("base64Encode") { js.base64Encode("中文") }
    for (input in listOf(null, "", " ", "\n", "YQ", "YQ==", "YQ= ", "x", "AP8=", "AA//",
        "-_8", "YWJj", "a b c d", "中文", "a?bc!", "AA=A", "YQ==abc", "Zm9v", "Y!R==", "YQ===", "+-/_", "Y\u0000Q==")) {
        record("base64Decode") { js.base64Decode(input) }
        record("base64Decode(GBK)") { js.base64Decode(input, "GBK") }
        record("base64DecodeToByteArray") { js.base64DecodeToByteArray(input) }
        record("base64DecodeToByteArray(8)") { js.base64DecodeToByteArray(input, 8) }
    }
    for (hex in listOf("", " ", "F", "abc", "00 Fe", "ZZ", "ＦＦ", "fF", "ff00",
        "00", "e4b9a6f09f9880", "c080", "EDa080", "e4b9")) {
        record("hexDecodeToString") { js.hexDecodeToString(hex) }
        record("hexDecodeToByteArray") { js.hexDecodeToByteArray(hex) }
    }
    cryptoCases(js, analyzer, ::record)
    fileCases(js, analyzer, ::record)
    environmentCases(analyzer, ::record)
    fontCases(js, analyzer, ::record)
}

@Suppress("DEPRECATION")
private fun fontCases(js: JsExtensions, analyzer: AnalyzeRule, record: (String, () -> Any?) -> Unit) {
    val assets = InstrumentationRegistry.getInstrumentation().targetContext.assets
    val bytes = assets.open("font/number.ttf").use { it.readBytes() }
    val encoded = Base64.encodeToString(bytes, Base64.NO_WRAP)
    val font = checkNotNull(js.queryTTF(bytes))
    check(font === js.queryTTF(bytes, true) && font !== js.queryTTF(bytes, false))
    val copy = checkNotNull(js.queryBase64TTF(encoded))
    check(copy === js.queryTTF(encoded) && copy !== js.queryTTF(encoded, false))
    check(font.unicodeToGlyphId.isNotEmpty() && font.unicodeToGlyphId == copy.unicodeToGlyphId)
    record("queryTTF.map") { font.unicodeToGlyphId.toSortedMap() }
    record("queryTTF.null") { js.queryTTF(null) }
    record("queryTTF.invalid") { js.queryTTF(byteArrayOf(1), false) }
    record("queryBase64TTF.null") { js.queryBase64TTF(null) }
    val text = "0 12\t3\n雪😀\u200b\u3000"
    record("replaceFont") { js.replaceFont(text, font, copy) }
    record("replaceFont.filter") { js.replaceFont(text, font, copy, true) }
    record("replaceFont.null") { js.replaceFont(text, null, copy, true) }
    val edited = checkNotNull(js.queryTTF(bytes, false))
    val old = font.unicodeToGlyph.keys.first { font.getGlyfByUnicode(it) != null && !font.isBlankUnicode(it) }
    val input = String(Character.toChars(old))
    edited.glyphToUnicode[font.getGlyfByUnicode(old)] = 0x1f600
    check(js.replaceFont(input, font, edited) == "😀")
    record("replaceFont.remap") { js.replaceFont(input, font, edited, true) }
    edited.glyphToUnicode[null] = 'X'.code
    val missing = checkNotNull(js.queryTTF(bytes, false))
    missing.unicodeToGlyphId[old] = 0
    check(js.replaceFont(" $input\t", missing, edited) == " X\t")
    check(js.replaceFont(" $input\t", missing, edited, true) == " \t")
    record("replaceFont.reserved") { js.replaceFont(input, missing, edited) }
    for (call in listOf("queryTTF(result)", "queryTTF(result, false)", "queryBase64TTF(result)")) {
        record("rhino.$call") { analyzer.evalJS("java.$call.getGlyfIdByUnicode(48)", encoded) }
    }
    for (args in listOf("", ", true")) {
        record("rhino.replaceFont($args)") {
            analyzer.evalJS("var f=java.queryTTF(result); java.replaceFont('12 雪😀', f, f$args)", encoded).toString()
        }
    }
}

private fun environmentCases(plain: AnalyzeRule, record: (String, () -> Any?) -> Unit) {
    val source = BookSource(bookSourceName = "测试 雪", bookSourceUrl = "https://identity.invalid")
    val scoped = AnalyzeRule(source = source)
    check(plain.getSource() == null && scoped.getSource() === source)
    check(plain.androidId() != scoped.androidId())
    for ((scope, analyzer) in listOf("default" to plain, source.getKey() to scoped)) {
        val id = analyzer.androidId()
        check(id == analyzer.md5Encode16("${AppConst.androidId}:$scope"))
        check(id == analyzer.evalJS("java.androidId()").toString())
        record("androidId($scope)") { id.length }
        record("getSource($scope)") { analyzer.getSource()?.getKey() }
        record("rhino.getSource($scope)") {
            analyzer.evalJS("java.getSource() == null ? 'null' : java.getSource().getKey()").toString()
        }
    }
    val ids = List(16) { index ->
        val raw = if (index % 2 == 0) plain.randomUUID() else plain.evalJS("java.randomUUID()").toString()
        val uuid = UUID.fromString(raw)
        check(uuid.version() == 4 && uuid.variant() == 2 && uuid.toString() == raw)
        uuid
    }
    check(ids.toSet().size == ids.size)
    record("randomUUID(v4)") { ids.size }
    val ua = plain.getWebViewUA()
    check(ua.isNotBlank() && plain.evalJS("java.getWebViewUA()").toString() == ua)
    record("getWebViewUA") { ua }
    val previous = Debug.callback
    val messages = mutableListOf<String>()
    try {
        Debug.callback = object : Debug.Callback {
            override fun printLog(state: Int, msg: String) {
                messages.add("$state:" + msg.substringAfter("] "))
            }
        }
        val text = "调试 雪😀"
        check(plain.log(text) == text)
        plain.logType(null)
        plain.logType(text)
        check(plain.evalJS("java.log(result)", text).toString() == text)
        plain.evalJS("java.logType(result)", text)
        check(messages.take(4) == listOf("1:$text", "1:null", "1:java.lang.String", "1:$text"))
        check(messages.size == 5)
        record("log+logType") { messages.joinToString("|") }
    } finally {
        Debug.callback = previous
    }
}

private fun fileCases(js: JsExtensions, analyzer: AnalyzeRule, record: (String, () -> Any?) -> Unit) {
    val base = "ci-script-files"
    val folder = js.getFile(base)
    check(folder.mkdir())
    try {
        val path = "$base/书.txt"
        val data = "offline file 雪😀\nsecond"
        File(folder, "书.txt").writeText(data)
        File(folder, "empty.js").writeText(" \n")
        File(folder, "gb.txt").writeBytes("编码".toByteArray(charset("GBK")))
        for (name in listOf(path, "/$path", "$base/gb.txt", "$base/empty.js", "$base/missing")) {
            record("getFile") { js.getFile(name).name }
            record("rhino.getFile(null)") { analyzer.evalJS("java.getFile(result) == null", name) }
            record("readFile") { js.readFile(name) }
            record("readTxtFile") { js.readTxtFile(name) }
            record("readTxtFile(GBK)") { js.readTxtFile(name, "GBK") }
            record("importScript") { js.importScript(name) }
        }
        record("readTxtFile(invalid)") { js.readTxtFile(path, "bad-charset") }
        record("getFile(outside)") { js.getFile("../ci-outside").name }
        val current = InstrumentationRegistry.getArguments().getString("phase")
        if (current == null || current == "upgrade") {
            val nested = File(folder, "nested").apply { mkdir() }
            val keep = File(nested, "keep").apply { writeText(data) }
            check(runCatching { js.getTxtInFolder(base) }.isFailure)
            check(keep.readText() == data && File(folder, "书.txt").readText() == data)
            check(nested.deleteRecursively())
        }
        for (call in listOf("getFile(result).getName()", "bytesToStr(java.readFile(result))",
            "readTxtFile(result)", "readTxtFile(result, 'UTF-8')", "importScript(result)")) {
            record("rhino.$call") { analyzer.evalJS("java.$call", path).toString() }
        }
        for (rhino in listOf(false, true)) {
            val child = "$base/child"
            check(js.getFile(child).mkdir())
            js.getFile("$child/one.txt").writeText(data)
            record(if (rhino) "rhino.getTxtInFolder" else "getTxtInFolder") {
                if (rhino) analyzer.evalJS("java.getTxtInFolder(result)", child).toString()
                else js.getTxtInFolder(child)
            }
            check(!js.getFile(child).exists())
        }
        record("deleteFile") { js.deleteFile("$base/empty.js") }
        record("deleteFile(missing)") { js.deleteFile("$base/empty.js") }
        record("rhino.deleteFile") { analyzer.evalJS("java.deleteFile(result)", path).toString() }
        check(!js.getFile(path).exists() && !js.getFile("$base/empty.js").exists())
        val out = ByteArrayOutputStream()
        ZipOutputStream(out).use { zip ->
            for (entry in listOf("a.txt", "b.txt", "雪/c.txt", "d.txt")) {
                zip.putNextEntry(ZipEntry(entry))
                zip.write("$entry\n$data".toByteArray())
                zip.closeEntry()
            }
        }
        val hex = HexUtil.encodeHexStr(out.toByteArray())
        for (entry in listOf("a.txt", "雪/c.txt")) {
            record("getZipByteArrayContent($entry)") { js.getZipByteArrayContent(hex, entry) }
            record("getZipStringContent($entry)") { js.getZipStringContent(hex, entry) }
            record("getZipStringContent($entry,UTF-8)") { js.getZipStringContent(hex, entry, "UTF-8") }
        }
        // v1.3.1 advances twice after a non-match and dereferences the end of the stream.
        val phase = InstrumentationRegistry.getArguments().getString("phase")
        for (entry in listOf("b.txt", "d.txt", "none")) {
            val expected = if (entry == "none") null else "$entry\n$data"
            val reads = listOf(
                { js.getZipByteArrayContent(hex, entry)?.toString(Charsets.UTF_8) },
                { js.getZipStringContent(hex, entry) },
                { js.getZipStringContent(hex, entry, "UTF-8") }
            )
            for ((index, read) in reads.withIndex()) {
                if (phase == null || phase == "upgrade") {
                    org.junit.Assert.assertEquals(if (index == 0) expected else expected.orEmpty(), read())
                } else {
                    val failure = runCatching(read).exceptionOrNull()
                    check(failure is NullPointerException && failure.message == null)
                }
            }
        }
        for (call in listOf("bytesToStr(java.getZipByteArrayContent(result, 'a.txt'))",
            "getZipStringContent(result, '雪/c.txt')", "getZipStringContent(result, 'a.txt', 'UTF-8')")) {
            record("rhino.$call") { analyzer.evalJS("java.$call", hex).toString() }
        }
    } finally {
        folder.deleteRecursively()
    }
}

// Only synthetic data goes into the temporary fixture. Never upload this file with reports.
@Suppress("DEPRECATION")
internal fun exchangeScriptCrypto(file: File, write: Boolean) {
    val js: JsExtensions = BookSource()
    val data = "offline exchange 雪😀"
    val bytes = data.toByteArray()
    val aes = "AES/CBC/PKCS5Padding"
    val des = "DES/CBC/PKCS5Padding"
    val key = "0123456789abcdef"
    val iv = "fedcba9876543210"
    val short = key.take(8)
    val salt = iv.take(8)
    val rsa = js.createAsymmetricCrypto("RSA/ECB/PKCS1Padding")
    val signer = js.createSign("SHA256withRSA")
    fun encode(raw: ByteArray) = Base64.encodeToString(raw, Base64.NO_WRAP)
    if (write) {
        val encrypted = rsa.encrypt(bytes, true)
        check(!encrypted.contentEquals(rsa.encrypt(bytes, true)))
        file.writeText(listOf(
            encode(rsa.privateKey.encoded), encode(encrypted),
            encode(signer.publicKey.encoded), encode(signer.sign(bytes)),
            js.aesEncodeToBase64String(data, key, aes, iv),
            js.desEncodeToBase64String(data, short, des, salt),
            js.tripleDESEncodeBase64Str(data, key + salt, "CBC", "PKCS5Padding", salt)
        ).joinToString("\n"))
    } else {
        val rows = file.readLines()
        check(rows.size == 7)
        fun decode(index: Int) = Base64.decode(rows[index], Base64.NO_WRAP)
        val factory = KeyFactory.getInstance("RSA")
        rsa.setPrivateKey(factory.generatePrivate(PKCS8EncodedKeySpec(decode(0))))
        check(rsa.decrypt(decode(1), false).contentEquals(bytes))
        signer.setPublicKey(factory.generatePublic(X509EncodedKeySpec(decode(2))))
        check(signer.verify(bytes, decode(3)) && !signer.verify(bytes + 1.toByte(), decode(3)))
        check(js.aesDecodeToString(rows[4], key, aes, iv) == data)
        check(js.desDecodeToString(rows[5], short, des, salt) == data)
        check(js.tripleDESDecodeStr(rows[6], key + salt, "CBC", "PKCS5Padding", salt) == data)
    }
}

@Suppress("DEPRECATION")
private fun cryptoCases(js: JsExtensions, analyzer: AnalyzeRule, record: (String, () -> Any?) -> Unit) {
    val key = "0123456789abcdef"
    val iv = "fedcba9876543210"
    val aes = "AES/CBC/PKCS5Padding"
    val des = "DES/CBC/PKCS5Padding"
    val short = key.take(8)
    val salt = iv.take(8)
    val triple = key + salt
    val encodedKey = checkNotNull(js.base64Encode(key))
    val encodedIv = checkNotNull(js.base64Encode(iv))
    val encodedTriple = checkNotNull(js.base64Encode(triple))
    val aesArgs = "'$key', '$aes', '$iv'"
    val desArgs = "'$short', '$des', '$salt'"
    val tripleArgs = "'$triple', 'CBC', 'PKCS5Padding', '$salt'"
    val triple64Args = "'$encodedTriple', 'CBC', 'PKCS5Padding', '$salt'"
    for (call in listOf(
        "createSymmetricCrypto('AES', '$key').encryptBase64(result)",
        "createSymmetricCrypto('AES', java.strToBytes('$key')).encryptBase64(result)",
        "createSymmetricCrypto('$aes', '$key', '$iv').encryptBase64(result)",
        "createSymmetricCrypto('$aes', java.strToBytes('$key'), java.strToBytes('$iv')).encryptBase64(result)",
        "aesEncodeToBase64String(result, $aesArgs)",
        "bytesToStr(java.aesEncodeToBase64ByteArray(result, $aesArgs))",
        "bytesToStr(java.aesEncodeToByteArray(result, $aesArgs))",
        "aesEncodeArgsBase64Str(result, '$key', 'CBC', 'PKCS5Padding', '$iv')",
        "desEncodeToBase64String(result, $desArgs)", "desEncodeToString(result, $desArgs)",
        "tripleDESEncodeBase64Str(result, $tripleArgs)", "tripleDESEncodeArgsBase64Str(result, $triple64Args)"
    ).withIndex()) {
        record("rhino.encrypt(${call.index})") { analyzer.evalJS("java.${call.value}", "雪😀").toString() }
    }
    for (data in listOf("", "雪😀\u0000", "12345678".repeat(16))) {
        for (algorithm in listOf("MD5", "SHA-1", "SHA-256", "SHA-512", "invalid")) {
            record("digestHex($algorithm)") { js.digestHex(data, algorithm) }
            record("digestBase64Str($algorithm)") { js.digestBase64Str(data, algorithm) }
        }
        for (algorithm in listOf("HmacSHA1", "HmacSHA256", "invalid")) {
            record("HMacHex($algorithm)") { js.HMacHex(data, algorithm, key) }
            record("HMacBase64($algorithm)") { js.HMacBase64(data, algorithm, key) }
        }
        record("createSymmetricCrypto(string)") { js.createSymmetricCrypto("AES", key).encrypt(data) }
        record("createSymmetricCrypto(bytes)") { js.createSymmetricCrypto("AES", key.toByteArray()).encrypt(data) }
        record("createSymmetricCrypto(string,iv)") { js.createSymmetricCrypto(aes, key, iv).encrypt(data) }
        record("createSymmetricCrypto(bytes,iv)") {
            js.createSymmetricCrypto(aes, key.toByteArray(), iv.toByteArray()).encrypt(data)
        }
        val cipher = checkNotNull(js.aesEncodeToBase64String(data, key, aes, iv))
        check(js.aesDecodeToString(cipher, key, aes, iv) == data)
        record("aesEncodeToBase64String") { cipher }
        record("aesEncodeToBase64ByteArray") { js.aesEncodeToBase64ByteArray(data, key, aes, iv) }
        record("aesEncodeToByteArray") { js.aesEncodeToByteArray(data, key, aes, iv) }
        // v1.3.1 uses decryptStr even for this method named Encode.
        record("aesEncodeToString") { js.aesEncodeToString(cipher, key, aes, iv) }
        record("aesEncodeArgsBase64Str") { js.aesEncodeArgsBase64Str(data, key, "CBC", "PKCS5Padding", iv) }
        record("aesDecodeArgsBase64Str") { js.aesDecodeArgsBase64Str(cipher, encodedKey, "CBC", "PKCS5Padding", encodedIv) }
        for (input in listOf(cipher, "bad!")) {
            record("aesDecodeToString") { js.aesDecodeToString(input, key, aes, iv) }
            record("aesDecodeToByteArray") { js.aesDecodeToByteArray(input, key, aes, iv) }
            record("aesBase64DecodeToString") { js.aesBase64DecodeToString(input, key, aes, iv) }
            record("aesBase64DecodeToByteArray") { js.aesBase64DecodeToByteArray(input, key, aes, iv) }
        }
        val single = checkNotNull(js.desEncodeToBase64String(data, short, des, salt))
        record("desEncodeToBase64String") { single }
        record("desEncodeToString") { js.desEncodeToString(data, short, des, salt) }
        record("desDecodeToString") { js.desDecodeToString(single, short, des, salt) }
        record("desBase64DecodeToString") { js.desBase64DecodeToString(single, short, des, salt) }
        val tripled = checkNotNull(js.tripleDESEncodeBase64Str(data, triple, "CBC", "PKCS5Padding", salt))
        for ((i, pair) in listOf(
            cipher to "aesEncodeToString(result, $aesArgs)",
            cipher to "aesDecodeToString(result, $aesArgs)",
            cipher to "bytesToStr(java.aesDecodeToByteArray(result, $aesArgs))",
            cipher to "aesBase64DecodeToString(result, $aesArgs)",
            cipher to "bytesToStr(java.aesBase64DecodeToByteArray(result, $aesArgs))",
            cipher to "aesDecodeArgsBase64Str(result, '$encodedKey', 'CBC', 'PKCS5Padding', '$encodedIv')",
            single to "desDecodeToString(result, $desArgs)",
            single to "desBase64DecodeToString(result, $desArgs)",
            tripled to "tripleDESDecodeStr(result, $tripleArgs)",
            tripled to "tripleDESDecodeArgsBase64Str(result, $triple64Args)"
        ).withIndex()) {
            record("rhino.decrypt($i)") { analyzer.evalJS("java.${pair.second}", pair.first).toString() }
        }
        record("tripleDESEncodeBase64Str") { tripled }
        record("tripleDESDecodeStr") { js.tripleDESDecodeStr(tripled, triple, "CBC", "PKCS5Padding", salt) }
        record("tripleDESEncodeArgsBase64Str") {
            js.tripleDESEncodeArgsBase64Str(data, encodedTriple, "CBC", "PKCS5Padding", salt)
        }
        record("tripleDESDecodeArgsBase64Str") {
            js.tripleDESDecodeArgsBase64Str(tripled, encodedTriple, "CBC", "PKCS5Padding", salt)
        }
    }
    val message = "offline 雪😀".toByteArray()
    record("rhino.createAsymmetricCrypto") {
        analyzer.evalJS("""
            (function() {
                var rsa = java.createAsymmetricCrypto('RSA/ECB/PKCS1Padding');
                return java.bytesToStr(rsa.decrypt(rsa.encrypt(result, true), false));
            })()
        """.trimIndent(), "雪😀").toString()
    }
    record("rhino.createSign") {
        analyzer.evalJS("""
            (function() {
                var s = java.createSign('SHA256withRSA');
                return s.verify(result, s.sign(result));
            })()
        """.trimIndent(), message)
    }
    record("createAsymmetricCrypto") {
        val rsa = js.createAsymmetricCrypto("RSA/ECB/PKCS1Padding")
        rsa.decrypt(rsa.encrypt(message, true), false).contentEquals(message)
    }
    record("createSign") {
        val signer = js.createSign("SHA256withRSA")
        val signature = signer.sign(message)
        signer.verify(message, signature) && !signer.verify(message + 1.toByte(), signature)
    }
}
