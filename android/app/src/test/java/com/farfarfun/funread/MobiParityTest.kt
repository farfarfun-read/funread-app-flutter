package com.farfarfun.funread

import com.farfarfun.funread.lib.mobi.decompress.Lz77Decompressor
import com.farfarfun.funread.model.NativeCore
import kotlin.random.Random
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assume.assumeTrue
import org.junit.Test

class MobiParityTest {
    @Test
    fun compressedRecords() {
        assumeTrue(NativeCore.available)
        val decoder = Lz77Decompressor(4096)
        val random = Random(0x4d4f4249)
        for (opcode in 0..255) for (length in 0..16) {
            val input = byteArrayOf(65, 66, 67, opcode.toByte()) + random.nextBytes(length)
            assertArrayEquals(decoder.decompressOriginal(input), NativeCore.palmDoc(input, 4096))
        }
        for (distance in 0..2047) for (length in 0..7) {
            val code = 0x8000 or (distance shl 3) or length
            val input = byteArrayOf(65, 66, 67, (code shr 8).toByte(), code.toByte())
            assertArrayEquals(decoder.decompressOriginal(input), NativeCore.palmDoc(input, 4096))
        }
        assertNull(NativeCore.palmDoc(byteArrayOf(65, 66), 1))
    }

    @Test
    fun trailingEntriesAndMultibyteOverlap() {
        assumeTrue(NativeCore.available)
        val random = Random(131)
        for (flags in 0..255) for (overlap in 0..3) {
            val content = random.nextBytes(64)
            var data = content
            if (flags and 1 != 0) data += random.nextBytes(overlap) + byteArrayOf(overlap.toByte())
            repeat((flags shr 1).countOneBits()) { i ->
                data += if (i % 2 == 0) random.nextBytes(1) + byteArrayOf(0x82.toByte())
                    else random.nextBytes(128) + byteArrayOf(0x81.toByte(), 2)
            }
            assertEquals(content.size, NativeCore.mobiContentEnd(data, flags))
        }
        assertEquals(-1, NativeCore.mobiContentEnd(byteArrayOf(), 2))
        assertEquals(-1, NativeCore.mobiContentEnd(byteArrayOf(-1), 1))
    }
}
