package com.farfarfun.funread

import androidx.test.platform.app.InstrumentationRegistry
import cn.hutool.core.util.HexUtil
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.JsExtensions
import com.farfarfun.funread.model.analyzeRule.AnalyzeRule
import org.junit.Assert.assertEquals

internal fun offlineArchives(): String = buildString {
    val assets = InstrumentationRegistry.getInstrumentation().context.assets
    val js: JsExtensions = BookSource()
    val analyzer = AnalyzeRule()
    val entry = "book.txt"
    val data = "offline book 雪😀\nsecond"
    fun verify(label: String, expected: String, value: String) {
        assertEquals(label, expected, value)
        appendLine("$label=${value.toByteArray().contentToString()}")
    }
    for ((ext, unpack) in listOf("zip" to "unzipFile", "rar" to "unrarFile", "7z" to "un7zFile")) {
        val name = "ci.$ext"
        val input = js.getFile(name)
        val dest = "ArchiveTemp/${js.md5Encode16(name)}"
        val folder = js.getFile(dest)
        check(!input.exists() && !folder.exists())
        try {
            val bytes = assets.open(name).use { it.readBytes() }
            input.writeBytes(bytes)
            for (method in listOf(unpack, "unArchiveFile")) {
                for (rhino in listOf(false, true)) {
                    val label = "$name.$method.rhino=$rhino"
                    val result = if (rhino) analyzer.evalJS("java.$method(result)", name).toString()
                        else when (method) {
                            "unzipFile" -> js.unzipFile(name)
                            "unrarFile" -> js.unrarFile(name)
                            "un7zFile" -> js.un7zFile(name)
                            else -> js.unArchiveFile(name)
                        }
                    verify(label, dest, result)
                    verify("$label.content", data, js.readTxtFile("$dest/$entry", "UTF-8"))
                    check(folder.deleteRecursively() && input.readBytes().contentEquals(bytes))
                }
            }
            val hex = HexUtil.encodeHexStr(bytes)
            val rar = ext == "rar"
            val kind = if (rar) "Rar" else "7z"
            // The 7z reader can unpack files, but v1.3.1 cannot seek in a script byte stream.
            // ZIP also exercises the successful auto-detection path through the same 7z API.
            fun read(label: String, path: String, call: () -> String) {
                if (ext != "7z" || path != entry) {
                    verify("$ext.$label", if (path == entry) data else "", call())
                    return
                }
                val error = checkNotNull(runCatching(call).exceptionOrNull()) { "$label unexpectedly read 7z" }
                val reason = "Current client reader does not support seeking a device"
                val chain = generateSequence(error) { it.cause }.take(8).toList()
                if (chain.none { it.message?.contains(reason) == true }) throw error
                appendLine("$ext.$label=${chain.map { it.javaClass.name }} $reason")
            }
            for (path in listOf(entry, "missing")) {
                read("$kind.bytes.$path", path) {
                    val raw = if (rar) js.getRarByteArrayContent(hex, path) else js.get7zByteArrayContent(hex, path)
                    if (path != entry) check(raw == null)
                    raw?.toString(Charsets.UTF_8).orEmpty()
                }
                read("$kind.auto.$path", path) {
                    if (rar) js.getRarStringContent(hex, path) else js.get7zStringContent(hex, path)
                }
                read("$kind.utf8.$path", path) {
                    if (rar) js.getRarStringContent(hex, path, "UTF-8") else js.get7zStringContent(hex, path, "UTF-8")
                }
            }
            for (call in listOf("bytesToStr(java.get${kind}ByteArrayContent(result, '$entry'))",
                "get${kind}StringContent(result, '$entry')", "get${kind}StringContent(result, '$entry', 'UTF-8')")) {
                read(call, entry) { analyzer.evalJS("java.$call", hex).toString() }
            }
        } finally {
            folder.deleteRecursively()
            input.delete()
        }
    }
    verify("empty", "", js.unArchiveFile(""))
    check(runCatching { js.unArchiveFile("ci.txt") }.exceptionOrNull() is IllegalArgumentException)
    check(runCatching { js.unArchiveFile("../ci.zip") }.exceptionOrNull() is SecurityException)
    appendLine("suffix and path rejected")
}
