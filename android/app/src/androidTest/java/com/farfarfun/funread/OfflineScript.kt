package com.farfarfun.funread

import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.JsExtensions
import com.farfarfun.funread.model.analyzeRule.AnalyzeRule
import com.farfarfun.funread.utils.EncoderUtils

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
        "htmlFormat('<p>雪</p>')", "toNumChapter('第一百二十章')", "s2t('书')", "t2s('書')"
    )) record("rhino.$call") { analyzer.evalJS("java.$call", value).toString() }
    for (text in listOf("", "雪😀", "繁體與简体", "第十章 尾", "第００３节", "<p>段</p><img src='1'>")) {
        record("htmlFormat") { js.htmlFormat(text) }
        record("toNumChapter") { js.toNumChapter(text) }
        record("t2s") { js.t2s(text) }
        record("s2t") { js.s2t(text) }
    }
    record("toNumChapter(null)") { js.toNumChapter(null) }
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
        "-_8", "YWJj", "a b c d", "中文", "a?bc!", "AA=A", "YQ==abc", "Zm9v")) {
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
    cryptoCases(js, ::record)
}

@Suppress("DEPRECATION")
private fun cryptoCases(js: JsExtensions, record: (String, () -> Any?) -> Unit) {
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
