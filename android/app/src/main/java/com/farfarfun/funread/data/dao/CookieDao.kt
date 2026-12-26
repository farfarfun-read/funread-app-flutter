package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.entities.Cookie

interface CookieDao {
    val database: AppDatabase

    fun get(url: String): Cookie? = database.first("Cookie.get", url, read = Row::readCookie)

    fun getOkHttpCookies(): List<Cookie> = database.rows("Cookie.getOkHttpCookies", read = Row::readCookie)

    fun insert(vararg cookie: Cookie) { database.batch("cookies.insert", cookie, ::bindCookie) }

    fun update(vararg cookie: Cookie) { database.batch("cookies.update", cookie, ::bindCookie) }

    fun delete(url: String) { database.execute("Cookie.delete", url) }

    fun deleteOkHttp() { database.execute("Cookie.deleteOkHttp") }
}
