package com.farfarfun.funread.utils

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.model.NativeCore
import java.io.File
import java.io.IOException

class ACache private constructor(private val root: String, private val size: Long, private val count: Int) {
    companion object {
        fun get(
            cacheName: String = "ACache", maxSize: Long = 50_000_000,
            maxCount: Int = Int.MAX_VALUE, cacheDir: Boolean = true
        ): ACache {
            val parent = if (cacheDir) appCtx.cacheDir else appCtx.filesDir
            return ACache(File(parent, cacheName).absolutePath, maxSize, maxCount)
        }
    }

    fun put(key: String, value: String) = put(key, value, 0)

    fun put(key: String, value: String, saveTime: Int) {
        try {
            put(key, value.toByteArray(), saveTime)
        } catch (error: IOException) {
            error.printOnDebug()
        }
    }

    fun put(key: String, value: ByteArray, saveTime: Int) {
        if (!NativeCore.writeCache(root, key.hashCode().toString(), value, saveTime, size, count)) {
            throw IOException("缓存写入失败")
        }
    }

    fun getAsString(key: String) = getAsBinary(key)?.decodeToString()
    fun getAsBinary(key: String) = NativeCore.readCache(root, key.hashCode().toString(), size)
    fun remove(key: String) = NativeCore.writeCache(root, key.hashCode().toString(), null, 0, size, count)
}
