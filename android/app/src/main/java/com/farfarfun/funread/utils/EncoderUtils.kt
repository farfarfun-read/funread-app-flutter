package com.farfarfun.funread.utils

import android.util.Base64
import com.farfarfun.funread.model.NativeCore

/**
 * 编码工具 escape base64
 */
@Suppress("unused")
object EncoderUtils {

    fun escape(src: String): String {
        if (NativeCore.available) {
            NativeCore.escape(src.toCharArray())?.let { return it.toString(Charsets.US_ASCII) }
        }
        val tmp = StringBuilder()
        for (char in src) {
            val charCode = char.code
            if (charCode in 48..57 || charCode in 65..90 || charCode in 97..122) {
                tmp.append(char)
                continue
            }

            val prefix = when {
                charCode < 16 -> "%0"
                charCode < 256 -> "%"
                else -> "%u"
            }
            tmp.append(prefix).append(charCode.toString(16))
        }
        return tmp.toString()
    }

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
        if (NativeCore.available) {
            NativeCore.convert(bytes, NativeCore.BASE64_ENCODE or (flags and 15))?.let {
                return it.toString(Charsets.US_ASCII)
            }
        }
        return Base64.encodeToString(bytes, flags)
    }
    
    @JvmOverloads
    fun base64DecodeToByteArray(str: String, flags: Int = Base64.DEFAULT): ByteArray {
        return nativeBase64Decode(str, flags) ?: Base64.decode(str, flags)
    }

    internal fun nativeBase64Decode(str: String, flags: Int): ByteArray? {
        if (!NativeCore.available) return null
        return NativeCore.convert(str.toByteArray(), NativeCore.BASE64_DECODE or (flags and 15))
    }

}
