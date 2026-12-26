package com.farfarfun.funread.utils

import java.util.BitSet

private val notNeedEncodingQuery: BitSet by lazy {
    val bitSet = BitSet(256)
    for (i in 'a'.code..'z'.code) {
        bitSet.set(i)
    }
    for (i in 'A'.code..'Z'.code) {
        bitSet.set(i)
    }
    for (i in '0'.code..'9'.code) {
        bitSet.set(i)
    }
    for (char in "!$&()*+,-./:;=?@[\\]^_`{|}~") {
        bitSet.set(char.code)
    }
    return@lazy bitSet
}

private val notNeedEncodingForm: BitSet by lazy {
    val bitSet = BitSet(256)
    for (i in 'a'.code..'z'.code) {
        bitSet.set(i)
    }
    for (i in 'A'.code..'Z'.code) {
        bitSet.set(i)
    }
    for (i in '0'.code..'9'.code) {
        bitSet.set(i)
    }
    for (char in "*-._") {
        bitSet.set(char.code)
    }
    return@lazy bitSet
}

internal fun legacyEncodedQuery(str: String): Boolean {
    var needEncode = false
    var i = 0
    while (i < str.length) {
        val c = str[i]
        if (notNeedEncodingQuery.get(c.code)) {
            i++
            continue
        }
        if (c == '%' && i + 2 < str.length) {
            // 判断是否符合urlEncode规范
            val c1 = str[++i]
            val c2 = str[++i]
            if (isDigit16Char(c1) && isDigit16Char(c2)) {
                i++
                continue
            }
        }
        // 其他字符，肯定需要urlEncode
        needEncode = true
        break
    }

    return !needEncode
}

internal fun legacyEncodedForm(str: String): Boolean {
    var needEncode = false
    var i = 0
    while (i < str.length) {
        val c = str[i]
        if (notNeedEncodingForm.get(c.code)) {
            i++
            continue
        }
        if (c == '%' && i + 2 < str.length) {
            // 判断是否符合urlEncode规范
            val c1 = str[++i]
            val c2 = str[++i]
            if (isDigit16Char(c1) && isDigit16Char(c2)) {
                i++
                continue
            }
        }
        // 其他字符，肯定需要urlEncode
        needEncode = true
        break
    }

    return !needEncode
}

/**
 * 判断c是否是16进制的字符
 */
private fun isDigit16Char(c: Char): Boolean {
    return c in '0'..'9' || c in 'A'..'F' || c in 'a'..'f'
}

internal fun legacyBaseUrl(url: String): String? {
    if (url.startsWith("http://", true)
        || url.startsWith("https://", true)
    ) {
        val index = url.indexOf("/", 9)
        return if (index == -1) {
            url
        } else url.substring(0, index)
    }
    return null
}
