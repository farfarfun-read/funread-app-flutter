package com.farfarfun.funread.lib.mobi.decompress

interface Decompressor {

    fun decompress(data: ByteArray): ByteArray

}
