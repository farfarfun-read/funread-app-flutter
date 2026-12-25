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
