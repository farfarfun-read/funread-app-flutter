package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BaseSource

internal fun BaseSource?.saveSourceVariable(key: String, value: String?) {
    val source = checkNotNull(this) { "源不存在" }
    check(key.isNotBlank() && source.getKey() == key) { "源地址已改变，请重新打开变量编辑器" }
    appDb.runInTransaction {
        source.setVariable(value)
        check(source.getVariable() == value.orEmpty()) { "源变量保存失败" }
    }
}

internal object ScriptCache {
    fun put(key: String, value: String, seconds: Int) {
        val deadline = if (seconds == 0) 0L else System.currentTimeMillis() + seconds.toLong() * 1000L
        appDb.cacheDao.insert(com.farfarfun.funread.data.entities.Cache(key, value, deadline))
    }

    fun get(key: String) = appDb.cacheDao.get(key, System.currentTimeMillis())

    fun delete(key: String) = appDb.cacheDao.delete(key)
}
