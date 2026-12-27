package com.farfarfun.funread

import com.farfarfun.funread.lib.mobi.decompress.Lz77Decompressor
import com.farfarfun.funread.lib.mobi.decompress.OriginalHuffcdic
import com.farfarfun.funread.lib.mobi.decompress.OriginalPalmDoc
import com.farfarfun.funread.lib.mobi.MobiReader
import com.farfarfun.funread.lib.mobi.readMobiEntryHeaders
import com.farfarfun.funread.lib.mobi.readOriginalHeaders
import com.farfarfun.funread.api.RowReference
import java.nio.ByteBuffer
import kotlin.random.Random
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class MobiParityTest {
    @Test
    fun huffRecordsMatchOriginalAcrossDictionaryBlocksAndBitBoundaries() {
        fun huff(prefix: Int): ByteBuffer = ByteBuffer.allocate(24 + 1024 + 256).apply {
            put("HUFF".toByteArray()).putInt(24).putInt(24).putInt(1048)
            position(24)
            repeat(256) { putInt(prefix) }
        }
        fun cdic(literal: Boolean, first: ByteArray, second: ByteArray): ByteArray {
            val flag = if (literal) 0x8000 else 0
            return ByteBuffer.allocate(24 + first.size + second.size).apply {
                put("CDIC".toByteArray()).putInt(16).putInt(4).putInt(1)
                putShort(4).putShort((6 + first.size).toShort())
                putShort((flag or first.size).toShort()).put(first)
                putShort((flag or second.size).toShort()).put(second)
            }.array()
        }
        val literals = cdic(true, "A".toByteArray(), "雪😀".toByteArray())
        // Two-bit codes 11,10,01,00 address entries 0..3 in reverse order.
        val nested = cdic(false, byteArrayOf(0xee.toByte()), byteArrayOf(0x76))
        fun compare(table: ByteBuffer, samples: List<ByteArray>) {
            val records = arrayOf(table.array(), literals, nested)
            val original = OriginalHuffcdic(records)
            val packed = checkNotNull(RowReference.mobiHuffDictionary(records))
            val dictionary = ByteBuffer.allocateDirect(packed.size).apply { put(packed); flip() }.asReadOnlyBuffer()
            for (input in samples) {
                val expected = original.decompress(input)
                assertArrayEquals(expected, RowReference.mobiHuff(input, dictionary, expected.size))
                if (expected.isNotEmpty()) assertNull(RowReference.mobiHuff(input, dictionary, expected.size - 1))
            }
            assertNull(RowReference.mobiHuff(byteArrayOf(0), ByteBuffer.wrap(packed), 4096))
            assertNull(RowReference.mobiHuffDictionary(records.copyOfRange(0, 2)))
        }
        val random = Random(17480)
        compare(huff(0x382), List(128) { random.nextBytes(it % 32) } + byteArrayOf(0, 0, 0))

        // A zero nine-bit prefix takes a tenth bit. Ending mid-code only drops that code.
        val longCodes = huff(9).apply {
            position(1048 + 8 * 8)
            putInt(1).putInt(2).putInt(0).putInt(1)
        }
        val stream = buildString {
            repeat(40) { append("000000001" + "0000000001" + "000000010" + "0000000000") }
        }.chunked(8).map { it.toInt(2).toByte() }.toByteArray()
        compare(longCodes, (0..stream.size).map { stream.copyOf(it) })
    }

    @Test
    fun indexHeaderBoundsAreCheckedBeforeCopyingTagDefinitions() {
        val header = ByteBuffer.allocate(72)
        header.put("INDX".toByteArray()).putInt(56).putInt(24, 2).putInt(52, 1)
        header.position(56)
        header.put("TAGX".toByteArray()).putInt(16).putInt(3)
        assertArrayEquals(intArrayOf(2, 1, 3, 68, 72), RowReference.mobiIndexHeader(header.array()))
        for (length in 0 until 72) assertNull(RowReference.mobiIndexHeader(header.array().copyOf(length)))
        header.putInt(4, Int.MAX_VALUE)
        assertNull(RowReference.mobiIndexHeader(header.array()))
    }

    @Test
    fun indexTagsPreserveOrderAndRepeatedValues() {
        val data = ByteBuffer.allocate(84)
        data.put("INDX".toByteArray()).putInt(20, 76).putInt(24, 2)
        data.position(56)
        data.put(byteArrayOf(1, 65, 5, -127, -126, -125, -124, 1, -128))
        data.position(68)
        data.put(byteArrayOf(1, 66, 2, -119, -118))
        data.position(76)
        data.put("IDXT".toByteArray()).putShort(56).putShort(68)
        val tags = byteArrayOf(1, 1, 1, 0, 6, 2, 6, 0)
        val expected = intArrayOf(56, 2, 1, 1, 1, 6, 4, 2, 3, 4, 128, 68, 2, 1, 0, 6, 2, 9, 10)
        assertArrayEquals(expected, RowReference.mobiIndex(data.array(), tags, 1))
        assertNull(RowReference.mobiIndex(data.array().copyOf(83), tags, 1))
        assertNull(RowReference.mobiIndex(data.array(), tags.copyOf(7), 1))
    }

    @Test
    fun cncxOffsetsPreserveVariableLengthPrefixes() {
        val bytes = ByteBuffer.allocate(40000)
        val expected = mutableListOf<Int>()
        for (size in listOf(0, 1, 127, 128, 129, 16383, 16384)) {
            val key = bytes.position()
            if (size >= 16384) bytes.put((size shr 14).toByte())
            if (size >= 128) bytes.put(((size shr 7) and 127).toByte())
            bytes.put((128 or (size and 127)).toByte())
            expected.addAll(listOf(key, bytes.position(), size))
            bytes.put(ByteArray(size))
        }
        assertArrayEquals(expected.toIntArray(), RowReference.mobiCncx(bytes.array().copyOf(bytes.position())))
        assertNull(RowReference.mobiCncx(bytes.array().copyOf(bytes.position() - 1)))
    }

    @Test
    fun kf8FragmentsUseByteOffsetsAndCanBeInsertedOutOfOrder() {
        val random = Random(131)
        repeat(500) {
            val size = random.nextInt(1, 100)
            val input = random.nextBytes(size + 128)
            val expected = input.take(size).toMutableList()
            val parts = mutableListOf<Int>()
            repeat(8) {
                val at = random.nextInt(expected.size + 1)
                val length = random.nextInt(17)
                val offset = random.nextInt(129 - length)
                parts.addAll(listOf(at, offset, length))
                expected.addAll(at, input.copyOfRange(size + offset, size + offset + length).asList())
            }
            assertArrayEquals(expected.toByteArray(), RowReference.kf8Section(input, size, parts.toIntArray()))
        }
        assertNull(RowReference.kf8Section(byteArrayOf(1), 1, intArrayOf(0, 0)))
    }

    @Test
    fun recordHeadersMatchByteBufferForBothBookVersions() {
        val reader = MobiReader()
        val random = Random(131)
        for (version in listOf(6, 7, 8, 9)) for (encoding in listOf(65001, 1252)) repeat(100) {
            val bytes = random.nextBytes(300)
            val header = ByteBuffer.wrap(bytes)
            header.position(16)
            header.put("MOBI".toByteArray())
            header.putInt(28, encoding).putInt(36, version)
            header.putInt(84, 264).putInt(88, 36)
            header.putInt(128, header.getInt(128) and 64.inv())
            assertEquals(if (version >= 8) 24 else 19, RowReference.mobiHeader(bytes)?.size)
            val direct = ByteBuffer.allocateDirect(bytes.size).put(bytes)
            val expected = reader.readOriginalHeaders(header.duplicate())
            assertEquals(expected, reader.readMobiEntryHeaders(direct))
            assertEquals(expected, reader.readMobiEntryHeaders(header))
            val slice = ByteBuffer.allocate(307).apply { position(7) }.slice().put(bytes)
            assertEquals(expected, reader.readMobiEntryHeaders(slice))
            assertNull(RowReference.mobiHeader(bytes.copyOf(299)))
            header.putInt(16, 0)
            assertNull(RowReference.mobiHeader(bytes))
        }
    }

    @Test
    fun extendedMetadataReadsFromTheRecordSlice() {
        val data = ByteBuffer.allocate(64)
        data.position(19)
        data.put("EXTH".toByteArray()).putInt(34).putInt(2)
        data.putInt(100).putInt(10).putShort(1)
        data.putInt(121).putInt(12).putInt(-1)
        val bytes = data.array().copyOf(data.position())
        assertArrayEquals(intArrayOf(100, 20, 2, 121, 30, 4), RowReference.mobiExth(bytes, 19))
        assertNull(RowReference.mobiExth(bytes, 0))
        assertNull(RowReference.mobiExth(bytes.copyOf(bytes.size - 1), 19))
    }

    @Test
    fun kf6RecordSplitsPreserveRegexBytePositions() {
        val tags = listOf("", "<PAGEBREAK>", "< MBP:pagebreak/>", "<\tpagebreak id='99'>",
            "<mbp:pagebreak-x><pagebreak>", "<<PageBreak>", "<pagebrea", "<mbp:pa<pagebreak>")
        for (tag in tags) {
            val data = "书😀${tag}body<mbp:pagebreak/>end".toByteArray()
            val expected = "(?i)<\\s*(?:mbp:)?pagebreak[^>]*>".toRegex().findAll(String(data, Charsets.ISO_8859_1))
                .flatMap { listOf(it.range.first, it.range.last + 1) }.toList()
            for (step in 1..data.size) {
                var state = 0
                var start = 0
                val actual = mutableListOf<Int>()
                for (base in data.indices step step) {
                    val block = data.copyOfRange(base, minOf(base + step, data.size))
                    val ranges = checkNotNull(RowReference.mobiPageBreaks(block, base, state, start, false))
                    state = ranges[0]
                    start = ranges[1]
                    actual.addAll(ranges.drop(2))
                }
                assertEquals("$tag/$step", expected, actual)
            }
        }
    }

    @Test
    fun pdbRecordDirectory() {
        val random = Random(131)
        for (count in listOf(0, 1, 2, 13, 256, 65535)) {
            val bytes = random.nextBytes(count * 8)
            val buffer = ByteBuffer.wrap(bytes)
            val expected = IntArray(count) { buffer.getInt(it * 8) }
            assertArrayEquals(expected, RowReference.pdbOffsets(bytes))
            assertNull(RowReference.pdbOffsets(bytes + 0.toByte()))
        }
        assertNull(RowReference.pdbOffsets(ByteArray(65536 * 8)))
    }

    @Test
    fun compressedRecords() {
        val original = OriginalPalmDoc(4096)
        val decoder = Lz77Decompressor(4096)
        val random = Random(0x4d4f4249)
        for (opcode in 0..255) for (length in 0..16) {
            val input = byteArrayOf(65, 66, 67, opcode.toByte()) + random.nextBytes(length)
            assertArrayEquals(original.decompress(input), decoder.decompress(input))
        }
        for (distance in 0..2047) for (length in 0..7) {
            val code = 0x8000 or (distance shl 3) or length
            val input = byteArrayOf(65, 66, 67, (code shr 8).toByte(), code.toByte())
            assertArrayEquals(original.decompress(input), decoder.decompress(input))
        }
        assertNull(RowReference.palmDoc(byteArrayOf(65, 66), 1))
    }

    @Test
    fun trailingEntriesAndMultibyteOverlap() {
        val random = Random(131)
        for (flags in 0..255) for (overlap in 0..3) {
            val content = random.nextBytes(64)
            var data = content
            if (flags and 1 != 0) data += random.nextBytes(overlap) + byteArrayOf(overlap.toByte())
            repeat((flags shr 1).countOneBits()) { i ->
                data += if (i % 2 == 0) random.nextBytes(1) + byteArrayOf(0x82.toByte())
                    else random.nextBytes(128) + byteArrayOf(0x81.toByte(), 2)
            }
            assertEquals(content.size, RowReference.mobiContentEnd(data, flags))
        }
        assertEquals(-1, RowReference.mobiContentEnd(byteArrayOf(), 2))
        assertEquals(-1, RowReference.mobiContentEnd(byteArrayOf(-1), 1))
    }
}
