package com.farfarfun.funread.utils

import android.util.Base64

/**
 * 编码工具 escape base64
 */
@Suppress("unused")
object EncoderUtils {

    fun escape(src: String) = escapeUnits(src)

    @JvmOverloads
    fun base64Decode(str: String, flags: Int = Base64.DEFAULT): String {
        val bytes = base64DecodeToByteArray(str, flags)
        return String(bytes)
    }

    @JvmOverloads
    fun base64Encode(str: String, flags: Int = Base64.NO_WRAP): String? {
        return base64Encode(str.toByteArray(), flags)
    }

    @JvmOverloads
    fun base64Encode(bytes: ByteArray, flags: Int = Base64.NO_WRAP): String {
        return encodeBase64Bytes(bytes, flags)
    }

    @JvmOverloads
    fun base64DecodeToByteArray(str: String, flags: Int = Base64.DEFAULT): ByteArray {
        return nativeBase64Decode(str, flags) ?: Base64.decode(str, flags)
    }

    internal fun nativeBase64Decode(str: String, flags: Int): ByteArray? {
        return decodeBase64Bytes(str, flags)
    }

}
