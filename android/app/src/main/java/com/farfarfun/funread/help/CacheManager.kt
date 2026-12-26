package com.farfarfun.funread.help

import androidx.annotation.Keep
import androidx.collection.LruCache
import com.farfarfun.funread.api.ScriptCache
import com.farfarfun.funread.model.analyzeRule.QueryTTF
import com.farfarfun.funread.utils.ACache
import com.farfarfun.funread.utils.memorySize

private val queryTTFMap = LruCache<String, QueryTTF>(4)

/**
 * 最多只缓存50M的数据,防止OOM
 */
private val memoryLruCache = object : LruCache<String, Any>(1024 * 1024 * 50) {

    override fun sizeOf(key: String, value: Any): Int {
        return when (value) {
            is ByteArray -> value.size.coerceAtLeast(1)
            is CharSequence -> value.toString().memorySize().coerceAtLeast(1)
            else -> value.toString().memorySize().coerceAtLeast(64)
        }
    }

}

object AppCacheManager {

    fun put(key: String, queryTTF: QueryTTF) {
        queryTTFMap.put(key, queryTTF)
    }

    fun getQueryTTF(key: String): QueryTTF? {
        return queryTTFMap[key]
    }

    fun trimMemory() {
        memoryLruCache.trimToSize(memoryLruCache.size() / 2)
        queryTTFMap.evictAll()
    }

    fun clearMemory() {
        memoryLruCache.evictAll()
        queryTTFMap.evictAll()
    }

    fun clearSourceVariables() {
        memoryLruCache.snapshot().keys.forEach {
            if (it.startsWith("v_")
                || it.startsWith("userInfo_")
                || it.startsWith("loginHeader_")
                || it.startsWith("sourceVariable_")
            ) {
                memoryLruCache.remove(it)
            }
        }
    }

}


@Keep
@Suppress("unused")
object CacheManager {

    /**
     * saveTime 单位为秒
     */
    @JvmOverloads
    fun put(key: String, value: Any, saveTime: Int = 0) {
        if (value is ByteArray) ACache.get().put(key, value, saveTime)
        else ScriptCache.put(key, value.toString(), saveTime)
    }

    fun putMemory(key: String, value: Any) {
        memoryLruCache.put(key, value)
    }

    //从内存中获取数据 使用lruCache
    fun getFromMemory(key: String): Any? {
        return memoryLruCache[key]
    }

    fun deleteMemory(key: String) {
        memoryLruCache.remove(key)
    }

    fun get(key: String): String? = ScriptCache.get(key)

    fun getInt(key: String): Int? {
        return get(key)?.toIntOrNull()
    }

    fun getLong(key: String): Long? {
        return get(key)?.toLongOrNull()
    }

    fun getDouble(key: String): Double? {
        return get(key)?.toDoubleOrNull()
    }

    fun getFloat(key: String): Float? {
        return get(key)?.toFloatOrNull()
    }

    fun getByteArray(key: String): ByteArray? {
        return ACache.get().getAsBinary(key)
    }

    fun putFile(key: String, value: String, saveTime: Int = 0) {
        ACache.get().put(key, value, saveTime)
    }

    fun getFile(key: String): String? {
        return ACache.get().getAsString(key)
    }

    fun delete(key: String) {
        ScriptCache.delete(key)
        deleteMemory(key)
        ACache.get().remove(key)
    }
}