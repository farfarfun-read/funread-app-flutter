package com.farfarfun.funread.api

import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.model.NativeCore
import java.io.File

internal class Resource(val data: ByteArray?, val href: String, val file: File? = null)

internal class EpubOutput(file: File) : java.io.Closeable {
    private val id = NativeCore.createEpub(file.path).also { check(it != 0L) { "创建 EPUB 失败" } }
    private var closed = false

    fun add(resource: Resource, title: String? = null, volume: Boolean = false) {
        check(NativeCore.writeEpub(id, resource.href, resource.data, resource.file?.path, title, volume)) {
            "写入 EPUB 资源失败 ${resource.href}"
        }
    }

    fun finish(metadata: ByteArray) {
        check(NativeCore.closeDocument(id, metadata)) { "写入 EPUB 目录失败" }
        closed = true
    }

    override fun close() {
        if (!closed) NativeCore.closeDocument(id, null)
    }
}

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

internal inline fun String.forEachExportImage(visit: (line: Int, start: Int, end: Int, src: String) -> Unit) {
    if ("<img" !in this) return
    val ranges = checkNotNull(NativeCore.exportImages(toCharArray()))
    for (i in ranges.indices step 5) {
        visit(ranges[i], ranges[i + 1], ranges[i + 2], substring(ranges[i + 3], ranges[i + 4]))
    }
}

internal fun String.epubImageLinks(resolve: (String) -> Pair<String, String>): String = buildString {
    var start = -1
    var end = 0
    var line = ""
    this@epubImageLinks.forEachExportImage { _, from, to, raw ->
        if (from != start) {
            append(line)
            append(this@epubImageLinks, end, from)
            start = from
            end = to
            line = this@epubImageLinks.substring(start, end)
        }
        // Match resolved URLs on the evolving line, in the order of tags in the original.
        val (src, href) = resolve(raw)
        line = line.replace(src, "../$href")
    }
    append(line)
    append(this@epubImageLinks, end, this@epubImageLinks.length)
    append('\n')
}

private fun scopeBytes(text: String): ByteArray {
    if (!AppPattern.unicodeDigits || text.all { it.code < 128 }) return text.toByteArray()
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
