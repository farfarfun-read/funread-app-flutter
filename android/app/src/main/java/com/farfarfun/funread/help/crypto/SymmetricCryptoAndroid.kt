package com.farfarfun.funread.help.crypto

import androidx.annotation.Keep
import com.farfarfun.funread.utils.decodeScriptBase64
import com.farfarfun.funread.utils.decodeScriptHex
import cn.hutool.crypto.symmetric.SymmetricCrypto
import com.farfarfun.funread.utils.EncoderUtils
import com.farfarfun.funread.utils.isHex
import java.io.InputStream
import java.nio.charset.Charset

@Keep
class SymmetricCryptoAndroid(
    algorithm: String,
    key: ByteArray?,
) : SymmetricCrypto(algorithm, key) {

    override fun encryptBase64(data: ByteArray): String {
        return EncoderUtils.base64Encode(encrypt(data))
    }

    override fun encryptBase64(data: String, charset: String?): String {
        return EncoderUtils.base64Encode(encrypt(data, charset))
    }

    override fun encryptBase64(data: String, charset: Charset?): String {
        return EncoderUtils.base64Encode(encrypt(data, charset))
    }

    override fun encryptBase64(data: String): String {
        return EncoderUtils.base64Encode(encrypt(data))
    }

    override fun encryptBase64(data: InputStream): String {
        return EncoderUtils.base64Encode(encrypt(data))
    }

    override fun decrypt(data: String): ByteArray {
        val bytes = if (data.isHex()) {
            requireNotNull(decodeScriptHex(data))
        } else {
            decodeScriptBase64(data)
        }
        return decrypt(bytes)
    }

}
