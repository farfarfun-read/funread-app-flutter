package com.farfarfun.funread.help.storage

import com.farfarfun.funread.utils.decodeScriptBase64
import cn.hutool.crypto.symmetric.AES
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.utils.encodeBase64Bytes
import com.farfarfun.funread.utils.MD5Utils
import java.nio.ByteBuffer
import java.nio.charset.StandardCharsets
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.Mac
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

class BackupAES(
    private val password: String = LocalConfig.password ?: ""
) {

    companion object {
        private const val V2_PREFIX = "v2:"
        private const val SALT_BYTES = 16
        private const val IV_BYTES = 12
        private const val GCM_TAG_BITS = 128
        private const val KEY_BYTES = 32
        private const val PBKDF2_ITERATIONS = 100_000
        private val secureRandom = SecureRandom()

        internal fun deriveKey(password: String, salt: ByteArray): ByteArray {
            val mac = Mac.getInstance("HmacSHA256")
            mac.init(SecretKeySpec(password.toByteArray(StandardCharsets.UTF_8), "HmacSHA256"))
            val result = ByteArray(KEY_BYTES)
            val block = ByteArray(salt.size + 4)
            System.arraycopy(salt, 0, block, 0, salt.size)
            // Single 32-byte block (block index = 1) matches HMAC-SHA256 output length (32 bytes)
            block[salt.size] = 0
            block[salt.size + 1] = 0
            block[salt.size + 2] = 0
            block[salt.size + 3] = 1
            var u = mac.doFinal(block)
            System.arraycopy(u, 0, result, 0, KEY_BYTES)
            for (i in 1 until PBKDF2_ITERATIONS) {
                u = mac.doFinal(u)
                for (j in 0 until KEY_BYTES) {
                    result[j] = (result[j].toInt() xor u[j].toInt()).toByte()
                }
            }
            return result
        }
    }

    private val legacyAes by lazy {
        AES(MD5Utils.md5Encode(password).encodeToByteArray(0, 16))
    }

    fun encryptBase64(plainText: String): String {
        val salt = ByteArray(SALT_BYTES).also { secureRandom.nextBytes(it) }
        val iv = ByteArray(IV_BYTES).also { secureRandom.nextBytes(it) }
        val keyBytes = deriveKey(password, salt)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(
            Cipher.ENCRYPT_MODE,
            SecretKeySpec(keyBytes, "AES"),
            GCMParameterSpec(GCM_TAG_BITS, iv)
        )
        val encrypted = cipher.doFinal(plainText.toByteArray(StandardCharsets.UTF_8))
        val payload = ByteBuffer.allocate(SALT_BYTES + IV_BYTES + encrypted.size)
            .put(salt)
            .put(iv)
            .put(encrypted)
            .array()
        return V2_PREFIX + encodeBase64Bytes(payload, 2)
    }

    fun decryptStr(cipherText: String): String {
        if (!cipherText.startsWith(V2_PREFIX)) {
            return legacyAes.decryptStr(cipherText)
        }
        val payload = decodeScriptBase64(cipherText.removePrefix(V2_PREFIX))
        require(payload.size > SALT_BYTES + IV_BYTES) { "Invalid encrypted backup payload" }
        val salt = payload.copyOfRange(0, SALT_BYTES)
        val iv = payload.copyOfRange(SALT_BYTES, SALT_BYTES + IV_BYTES)
        val encrypted = payload.copyOfRange(SALT_BYTES + IV_BYTES, payload.size)
        val keyBytes = deriveKey(password, salt)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(
            Cipher.DECRYPT_MODE,
            SecretKeySpec(keyBytes, "AES"),
            GCMParameterSpec(GCM_TAG_BITS, iv)
        )
        return String(cipher.doFinal(encrypted), StandardCharsets.UTF_8)
    }
}