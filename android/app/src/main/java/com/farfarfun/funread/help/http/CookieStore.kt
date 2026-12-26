@file:Suppress("unused")

package com.farfarfun.funread.help.http

import androidx.annotation.Keep
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.api.SourceCookies
import com.farfarfun.funread.help.http.api.CookieManagerInterface
import com.farfarfun.funread.utils.NetworkUtils
import com.farfarfun.funread.utils.removeCookie

@Keep
object CookieStore : CookieManagerInterface {

    /**
     *保存cookie到数据库，会自动识别url的二级域名
     */
    override fun setCookie(url: String, cookie: String?) {
        save { SourceCookies.store(NetworkUtils.getSubDomain(url), cookie.orEmpty()) }
    }

    private inline fun save(action: () -> Unit) {
        try {
            action()
        } catch (e: Exception) {
            AppLog.put("保存Cookie失败\n$e", e)
        }
    }

    override fun replaceCookie(url: String, cookie: String) {
        if (url.isNotEmpty() && cookie.isNotEmpty()) save {
            SourceCookies.merge(NetworkUtils.getSubDomain(url), cookie)
        }
    }

    override fun getCookie(url: String) = SourceCookies.header(url)

    fun getKey(url: String, key: String) = cookieToMap(getCookie(url))[key].orEmpty()

    override fun removeCookie(url: String) {
        SourceCookies.remove(NetworkUtils.getSubDomain(url))
        android.webkit.CookieManager.getInstance().removeCookie(url)
    }

    override fun cookieToMap(cookie: String) = cookieFields(cookie)

    override fun mapToCookie(cookieMap: Map<String, String>?): String? {
        if (cookieMap.isNullOrEmpty()) {
            return null
        }
        val builder = StringBuilder()
        cookieMap.keys.forEachIndexed { index, key ->
            if (index > 0) builder.append("; ")
            builder.append(key).append("=").append(cookieMap[key])
        }
        return builder.toString()
    }

    fun clear() {
        SourceCookies.clearOkHttp()
    }

}
