package com.farfarfun.funread

import android.os.ParcelFileDescriptor
import androidx.test.platform.app.InstrumentationRegistry
import cn.hutool.core.util.HexUtil
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.JsExtensions
import com.farfarfun.funread.lib.mobi.PDBFile
import com.farfarfun.funread.lib.mobi.KF6Book
import com.farfarfun.funread.lib.mobi.KF8Book
import com.farfarfun.funread.lib.mobi.MobiBook
import com.farfarfun.funread.lib.mobi.MobiReader
import com.farfarfun.funread.model.analyzeRule.AnalyzeRule
import com.farfarfun.funread.model.localBook.LocalBook
import me.ag2s.umdlib.domain.UmdBook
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

private fun mobiFixture(compressed: Boolean, huff: Boolean = false): String {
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
    // Split the page break itself across two text records.
    val midpoint = first.toByteArray().size + 5
    val left = encode(text.copyOf(midpoint))
    val right = encode(text.copyOfRange(midpoint, text.size))
    val records = if (huff) {
        header.putShort(0, 17480).putInt(108, 5).putInt(112, 3).putInt(116, 2)
        val table = ByteBuffer.allocate(1304).apply {
            put("HUFF".toByteArray()).putInt(24).putInt(24).putInt(1048)
            position(24)
            repeat(256) { putInt(0xff88) }
        }
        val dictionary = ByteBuffer.allocate(24 + left.size + right.size).apply {
            put("CDIC".toByteArray()).putInt(16).putInt(2).putInt(1)
            putShort(4).putShort((6 + left.size).toShort())
            for (part in listOf(left, right)) putShort((0x8000 or part.size).toShort()).put(part)
        }
        listOf(header.array(), byteArrayOf(-1), byteArrayOf(-2), table.array(), dictionary.array())
    } else listOf(header.array(), left, right)
    return readMobi(records) { mobi ->
        check(mobi is KF6Book)
        assertEquals(if (compressed) "新标题😀" else "离线 MOBI", mobi.metadata.title)
        assertEquals(if (compressed) listOf("作者甲", "B") else emptyList<String>(), mobi.metadata.author)
        assertEquals("123", mobi.metadata.identifier)
        assertEquals(listOf(first, second), mobi.sections.map { mobi.getSectionText(it) })
        val pos = (first + split).toByteArray().size
        assertEquals(mobi.sections[1], mobi.getSectionByHref("filepos:$pos"))
        mobi.sections.joinToString("|") { "${it.start}-${it.end}=${mobi.getSectionText(it)}" }
    }
}

private fun readMobi(records: List<ByteArray>, inspect: (MobiBook) -> String): String {
    var offset = 80 + records.size * 8
    val book = ByteBuffer.allocate(offset + records.sumOf { it.size })
    book.position(60)
    book.put("BOOKMOBI".toByteArray())
    book.position(76)
    book.putShort(records.size.toShort())
    for (record in records) {
        book.putInt(offset).putInt(0)
        offset += record.size
    }
    book.putShort(0)
    for (record in records) book.put(record)
    val folder = InstrumentationRegistry.getInstrumentation().targetContext.cacheDir
    val file = File.createTempFile("offline", ".mobi", folder)
    try {
        file.writeBytes(book.array())
        val mobi = MobiReader().readMobi(ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY))
        try {
            return inspect(mobi)
        } finally {
            mobi.close()
        }
    } finally {
        file.delete()
    }
}

private fun kf8Fixture(): String {
    val body = "<p></p>雪😀".toByteArray()
    val title = "离线 AZW3".toByteArray()
    val header = ByteBuffer.allocate(280 + title.size)
    header.putShort(1).putInt(4, body.size).putShort(8, 1).putShort(10, 4096)
    header.position(16)
    header.put("MOBI".toByteArray()).putInt(264).putInt(2).putInt(65001).putInt(456).putInt(8)
    header.putInt(84, 280).putInt(88, title.size).putInt(108, 11)
    header.putInt(192, 2).putInt(196, 1).putInt(244, 8).putInt(248, 5).putInt(252, 3)
    header.position(280)
    header.put(title)
    val fdst = ByteBuffer.allocate(20).put("FDST".toByteArray()).putInt(12).putInt(1).putInt(0).putInt(body.size)
    val records = mutableListOf(header.array(), body, fdst.array())
    // Each table has a TAGX definition, a single IDXT entry and optional CNCX text.
    fun index(label: String, tags: List<Int>, values: List<Int>, text: String? = null) {
        val root = ByteBuffer.allocate(68 + tags.size * 4)
        root.put("INDX".toByteArray()).putInt(56).putInt(24, 1).putInt(52, if (text == null) 0 else 1)
        root.position(56)
        root.put("TAGX".toByteArray()).putInt(root.capacity() - 56).putInt(1)
        for ((i, tag) in tags.withIndex()) {
            root.put(tag.toByte()).put((if (tag == 6) 2 else 1).toByte()).put((1 shl i).toByte()).put(0)
        }
        val bytes = label.toByteArray()
        val offset = 58 + bytes.size + values.size
        val entry = ByteBuffer.allocate(offset + 6)
        entry.put("INDX".toByteArray()).putInt(56).putInt(20, offset).putInt(24, 1)
        entry.position(56)
        entry.put(bytes.size.toByte()).put(bytes).put(((1 shl tags.size) - 1).toByte())
        for (value in values) entry.put((128 or value).toByte())
        entry.put("IDXT".toByteArray()).putShort(56)
        records.add(root.array())
        records.add(entry.array())
        if (text != null) {
            val string = text.toByteArray()
            records.add(byteArrayOf((128 or string.size).toByte()) + string)
        }
    }
    index("part", listOf(1, 6), listOf(1, 0, 7))
    index("3", listOf(2, 4, 6), listOf(0, 32, 0, 7), "p")
    index("chapter", listOf(3, 4, 6), listOf(0, 0, 32, 0), "第一章😀")
    records.add(byteArrayOf(1, 2, 3))
    return readMobi(records) { mobi ->
        check(mobi is KF8Book)
        val href = "kindle:pos:fid:0010:off:0000000000"
        val section = mobi.sections.single()
        val chapter = checkNotNull(mobi.toc).single()
        assertEquals("离线 AZW3", mobi.metadata.title)
        assertEquals("第一章😀", chapter.label)
        assertEquals(href, chapter.href)
        assertEquals(href, section.href)
        assertEquals(section, mobi.getSectionByHref(href))
        assertEquals(chapter, mobi.sectionIdMap[0]?.single())
        assertEquals("p", section.frags.single().selector)
        assertEquals("<p>雪😀</p>", mobi.getSectionText(section))
        assertEquals("<p>雪</p>", mobi.getTextByHref(href, href.dropLast(1) + "3"))
        check(mobi.getResourceByHref("kindle:embed:0001?mime=image/png").contentEquals(byteArrayOf(1, 2, 3)))
        check(mobi.getResourceByHref("kindle:flow:0001") == null)
        "${chapter.label} $href ${mobi.getSectionText(section)}"
    }
}

private fun umdFixture(): String {
    val directory = InstrumentationRegistry.getInstrumentation().targetContext.cacheDir
    val file = File.createTempFile("CI-umd", ".umd", directory)
    val chapters = listOf(
        "第一章 雪😀" to ("行\u2029".repeat(8191) + "甲😀乙"),
        "第二章\u2029续" to "",
        "终章" to "雪\u2028行\u2029\u2029结束"
    )
    val coverBytes = byteArrayOf(-1, -40, -1, -32, 0, 2, -1, -39)
    try {
        val sample = UmdBook()
        sample.header.title = "离线 UMD 😀"
        sample.header.author = "作者 雪"
        sample.header.bookType = "样本"
        sample.cover.coverData = coverBytes
        for ((title, text) in chapters) sample.chapters.addChapter(title, text)
        file.outputStream().use {
            sample.buildUmd(it)
            // The original reader looks for the next section even after the end record.
            it.write(0)
        }
        val book = LocalBook.importFile(android.net.Uri.fromFile(file))
        try {
            assertEquals(sample.header.title, book.name)
            assertEquals(sample.header.author, book.author)
            assertEquals(sample.header.bookType, book.kind)
            check(File(LocalBook.getCoverPath(book)).readBytes().contentEquals(coverBytes))
            val toc = LocalBook.getChapterList(book)
            assertEquals(chapters.map { it.first }, toc.map { it.title })
            assertEquals(chapters.indices.map { it.toString() }, toc.map { it.url })
            val sizes = toc.mapIndexed { index, chapter ->
                val text = LocalBook.getContent(book, chapter)
                assertEquals(chapters[index].second.replace('\u2029', '\n').ifEmpty { null }, text)
                text?.length
            }
            return listOf(book.name, book.author, book.kind, toc.map { it.title }, sizes).toString()
        } finally {
            appDb.bookDao.delete(book)
            File(LocalBook.getCoverPath(book)).delete()
        }
    } finally {
        file.delete()
    }
}

internal fun offlineArchives(): String = buildString {
    appendLine("umd=${umdFixture()}")
    appendLine("kf8=${kf8Fixture()}")
    appendLine("pdb=${pdbFixture()}")
    val plain = mobiFixture(false)
    assertEquals(plain, mobiFixture(false, huff = true))
    appendLine("kf6.false=$plain")
    appendLine("kf6.true=${mobiFixture(true)}")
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
