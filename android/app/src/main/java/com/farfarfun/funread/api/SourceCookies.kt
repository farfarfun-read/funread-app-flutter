package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Cookie
import com.farfarfun.funread.help.CacheManager
import com.farfarfun.funread.help.http.CookieManager
import com.farfarfun.funread.help.http.CookieStore
import com.farfarfun.funread.utils.NetworkUtils

// All persistent and session edits for a response use the same domain and ordering.
internal object SourceCookies {
    fun session(domain: String) = CacheManager.getFromMemory("${domain}_session_cookie") as? String

    fun persistent(domain: String): String =
        CacheManager.getFromMemory("${domain}_cookie") as? String ?: appDb.cookieDao.get(domain)?.cookie.orEmpty()

    @Synchronized
    fun store(domain: String, value: String) {
        appDb.cookieDao.insert(Cookie(domain, value))
        CacheManager.putMemory("${domain}_cookie", value)
    }

    @Synchronized
    fun merge(domain: String, saved: String, temporary: String = "") {
        if (saved.isNotEmpty()) {
            val old = persistent(domain)
            store(domain, if (old.isEmpty()) saved else CookieManager.mergeCookies(old, saved).orEmpty())
        }
        if (temporary.isNotEmpty()) {
            val merged = CookieManager.mergeCookies(session(domain), temporary).orEmpty()
            CacheManager.putMemory("${domain}_session_cookie", merged)
        }
    }

    @Synchronized
    fun remove(domain: String, key: String? = null) {
        if (key == null) {
            appDb.cookieDao.delete(domain)
            CacheManager.deleteMemory("${domain}_cookie")
            CacheManager.deleteMemory("${domain}_session_cookie")
            return
        }
        val saved = CookieStore.cookieToMap(persistent(domain))
        if (saved.remove(key) != null) store(domain, CookieStore.mapToCookie(saved).orEmpty())
        val temporary = CookieStore.cookieToMap(session(domain).orEmpty())
        if (temporary.remove(key) != null) {
            CacheManager.putMemory("${domain}_session_cookie", CookieStore.mapToCookie(temporary).orEmpty())
        }
    }

    fun header(url: String): String {
        val domain = NetworkUtils.getSubDomain(url)
        val fields = CookieManager.mergeCookiesToMap(persistent(domain), session(domain))
        // Bound the outgoing header without permanently dropping a random login field.
        return buildString {
            for ((key, value) in fields) {
                val separator = if (isEmpty()) "" else "; "
                if (length + separator.length + key.length + 1 + value.length > 4096) continue
                append(separator).append(key).append('=').append(value)
            }
        }
    }

    @Synchronized
    fun clearOkHttp() {
        val domains = appDb.cookieDao.getOkHttpCookies().map { it.url }
        appDb.cookieDao.deleteOkHttp()
        for (domain in domains) CacheManager.deleteMemory("${domain}_cookie")
    }
}
