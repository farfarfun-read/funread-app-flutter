package com.farfarfun.funread.lib.mobi.decompress

import com.farfarfun.funread.lib.mobi.MobiBook
import com.farfarfun.funread.lib.mobi.entities.MobiHeader
import com.farfarfun.funread.model.NativeCore
import java.nio.ByteBuffer

class HuffcdicDecompressor(book: MobiBook, header: MobiHeader) : Decompressor {
    private val recordSize = maxOf(4096, book.palmdoc.recordSize)
    private val dictionary: ByteBuffer

    init {
        // PDB record counts are unsigned 16-bit values. Check before allocating the array.
        require(header.huffcdic in 1..65535 && header.numHuffcdic in 2..(65535 - header.huffcdic)) {
            "Invalid HUFF/CDIC record range"
        }
        val records = Array(header.numHuffcdic) { book.getRecord(header.huffcdic + it).array() }
        val packed = requireNotNull(NativeCore.mobiHuffDictionary(records)) { "Invalid HUFF/CDIC dictionary" }
        // The decoder borrows this immutable buffer for each text record.
        dictionary = ByteBuffer.allocateDirect(packed.size).apply {
            put(packed)
            flip()
        }.asReadOnlyBuffer()
    }

    override fun decompress(data: ByteArray): ByteArray =
        requireNotNull(NativeCore.mobiHuff(data, dictionary, recordSize)) { "Invalid HUFF/CDIC text record" }
}
