package com.farfarfun.funread.lib.mobi.decompress

import com.farfarfun.funread.api.RowReference

class Lz77Decompressor(private val textRecordSize: Int) : Decompressor {
    override fun decompress(data: ByteArray) =
        requireNotNull(RowReference.palmDoc(data, textRecordSize)) { "Invalid PalmDOC record size" }
}
