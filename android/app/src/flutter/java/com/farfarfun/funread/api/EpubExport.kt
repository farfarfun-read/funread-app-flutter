package com.farfarfun.funread.api

import com.farfarfun.funread.constant.AppLog
import me.ag2s.epublib.domain.Resource
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.model.NativeCore

private fun render(model: String, href: String, vararg fields: String): Resource {
    val data = NativeCore.epubHtml(model.toCharArray(), Array(fields.size) { fields[it].toCharArray() },
        AppPattern.unicodeSpaces)
    return Resource(checkNotNull(data), href)
}

internal fun chapterResource(title: String, text: String, model: String, href: String): Resource =
    render(model, href, title, text)

internal fun publicResource(
    name: String, author: String, intro: String?, kind: String?, words: String?, model: String, href: String
): Resource = render(model, href, name, author, intro.orEmpty(), kind.orEmpty(), words.orEmpty())

private val unicodeDigits = Regex("\\d").matches("１")

private fun scopeBytes(text: String): ByteArray {
    if (!unicodeDigits || text.all { it.code < 128 }) return text.toByteArray()
    return ByteArray(text.length) { i ->
        val c = text[i]
        val digit = c.digitToIntOrNull()
        when {
            digit != null -> '0'.code + digit
            c.code < 128 -> c.code
            else -> -1
        }.toByte()
    }
}

internal fun validExportScope(text: String) = NativeCore.exportScope(scopeBytes(text))

internal fun exportVolumes(scope: String, count: Int, size: Int): List<IntArray> {
    val plan = requireNotNull(NativeCore.exportPlan(scopeBytes(scope), count, size)) { "Invalid EPUB chapter range or size" }
    if (plan[0].isNotEmpty()) {
        val ranges = scope.split(',')
        for (index in plan[0]) AppLog.put("Error expression : ${ranges[index]}; left > right")
    }
    return plan.drop(1)
}
