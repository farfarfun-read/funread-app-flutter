package com.farfarfun.funread.utils

/**
 * 编码工具 escape base64
 */
@Suppress("unused")
object EncoderUtils {

    fun escape(src: String) = escapeUnits(src)

    @JvmOverloads
    fun base64Decode(str: String, flags: Int = 0): String {
        val bytes = base64DecodeToByteArray(str, flags)
        return String(bytes)
    }

    @JvmOverloads
    fun base64Encode(str: String, flags: Int = 2): String? {
        return base64Encode(str.toByteArray(), flags)
    }

    @JvmOverloads
    fun base64Encode(bytes: ByteArray, flags: Int = 2): String {
        return encodeBase64Bytes(bytes, flags)
    }

    @JvmOverloads
    fun base64DecodeToByteArray(str: String, flags: Int = 0): ByteArray {
        return requireNotNull(decodeBase64Bytes(str, flags)) { "bad base-64" }
    }
}
