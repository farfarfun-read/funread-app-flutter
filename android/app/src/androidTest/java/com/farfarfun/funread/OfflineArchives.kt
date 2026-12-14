package com.farfarfun.funread

import android.os.ParcelFileDescriptor
import androidx.test.platform.app.InstrumentationRegistry
import cn.hutool.core.util.HexUtil
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.JsExtensions
import com.farfarfun.funread.lib.mobi.PDBFile
import com.farfarfun.funread.lib.mobi.KF6Book
import com.farfarfun.funread.lib.mobi.MobiReader
import com.farfarfun.funread.model.analyzeRule.AnalyzeRule
import org.junit.Assert.assertEquals
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer

private fun pdbFixture(): String {
    val directory = InstrumentationRegistry.getInstrumentation().targetContext.cacheDir
    val file = File.createTempFile("sample", ".mobi", directory)
    val payload = "雪😀".toByteArray()
    val data = ByteBuffer.allocate(108 + payload.size)
    data.put("Book".toByteArray())
    data.position(60)
    data.put("BOOKMOBI".toByteArray())
    data.position(76)
    data.putShort(3)
    for (offset in listOf(104, 108, 108)) data.putInt(offset).putInt(-1)
    data.position(104)
    data.putInt(0x00424344).put(payload)
    try {
        file.writeBytes(data.array())
        val book = PDBFile(ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY))
        try {
            assertEquals("BOOK", book.type)
            assertEquals("MOBI", book.creator)
            assertEquals(3, book.recordCount)
            val records = List(book.recordCount) { book.getRecordData(it).array().contentToString() }
            assertEquals(listOf("[0, 66, 67, 68]", "[]", payload.contentToString()), records)
            for (index in listOf(-1, 3)) {
                val error = runCatching { book.getRecordData(index) }.exceptionOrNull()
                check(error is IndexOutOfBoundsException && error.message == "Record index out of bounds")
            }
            return records.joinToString("|")
        } finally {
            book.close()
        }
    } finally {
        file.delete()
    }
}

private fun mobiFixture(compressed: Boolean): String {
    val first = "<p>甲😀</p>"
    val split = "<mbp:pagebreak/>"
    val second = "<p>第二节</p>"
    val text = (first + split + second).toByteArray()
    val title = "离线 MOBI".toByteArray()
    val fields = listOf(100 to "作者甲", 9999 to "ignored", 100 to "B", 503 to "First", 503 to "新标题😀")
    val extra = if (compressed) 12 + fields.sumOf { 8 + it.second.toByteArray().size } else 0
    val header = ByteBuffer.allocate(248 + extra + title.size)
    header.putShort((if (compressed) 2 else 1).toShort())
    header.putInt(4, text.size)
    header.putShort(8, 2)
    header.putShort(10, 4096)
    header.position(16)
    header.put("MOBI".toByteArray()).putInt(232).putInt(2).putInt(65001).putInt(123).putInt(6)
    header.putInt(84, 248 + extra).putInt(88, title.size)
    header.putInt(108, 3).putInt(244, -1)
    header.position(248)
    if (compressed) {
        header.putInt(128, 64)
        header.put("EXTH".toByteArray()).putInt(extra).putInt(fields.size)
        for ((kind, value) in fields) {
            val bytes = value.toByteArray()
            header.putInt(kind).putInt(8 + bytes.size).put(bytes)
        }
    }
    header.put(title)
    fun encode(data: ByteArray): ByteArray {
        if (!compressed) return data
        val out = ByteArrayOutputStream()
        for (block in data.toList().chunked(8)) {
            out.write(block.size)
            out.write(block.toByteArray())
        }
        return out.toByteArray()
    }
    // Split the page break itself across PalmDOC records.
    val midpoint = first.toByteArray().size + 5
    val left = encode(text.copyOf(midpoint))
    val right = encode(text.copyOfRange(midpoint, text.size))
    val start = 104 + header.capacity()
    val book = ByteBuffer.allocate(start + left.size + right.size)
    book.position(60)
    book.put("BOOKMOBI".toByteArray())
    book.position(76)
    book.putShort(3)
    for (offset in listOf(104, start, start + left.size)) book.putInt(offset).putInt(0)
    book.position(104)
    book.put(header.array()).put(left).put(right)
    val folder = InstrumentationRegistry.getInstrumentation().targetContext.cacheDir
    val file = File.createTempFile("offline", ".mobi", folder)
    try {
        file.writeBytes(book.array())
        val mobi = MobiReader().readMobi(ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY))
        try {
            check(mobi is KF6Book)
            assertEquals(if (compressed) "新标题😀" else "离线 MOBI", mobi.metadata.title)
            assertEquals(if (compressed) listOf("作者甲", "B") else emptyList<String>(), mobi.metadata.author)
            assertEquals("123", mobi.metadata.identifier)
            assertEquals(listOf(first, second), mobi.sections.map { mobi.getSectionText(it) })
            val pos = (first + split).toByteArray().size
            assertEquals(mobi.sections[1], mobi.getSectionByHref("filepos:$pos"))
            return mobi.sections.joinToString("|") { "${it.start}-${it.end}=${mobi.getSectionText(it)}" }
        } finally {
            mobi.close()
        }
    } finally {
        file.delete()
    }
}

internal fun offlineArchives(): String = buildString {
    appendLine("pdb=${pdbFixture()}")
    for (compressed in listOf(false, true)) appendLine("kf6.$compressed=${mobiFixture(compressed)}")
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
