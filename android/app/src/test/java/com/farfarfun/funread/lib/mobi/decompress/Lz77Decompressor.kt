package com.farfarfun.funread.lib.mobi.decompress

import com.farfarfun.funread.model.NativeCore

class Lz77Decompressor(private val textRecordSize: Int) : Decompressor {
    override fun decompress(data: ByteArray) =
        requireNotNull(NativeCore.palmDoc(data, textRecordSize)) { "Invalid PalmDOC record size" }
}
