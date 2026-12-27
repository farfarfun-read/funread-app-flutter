package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.help.globalExecutor
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.utils.getInt
import com.farfarfun.funread.utils.putInt

internal object ReadRecordApi {
    fun settings() = mapOf(
        "sort" to LocalConfig.getInt("readRecordSort"),
        "enabled" to AppConfig.enableReadRecord
    )

    fun sort(value: Int) {
        require(value in 0..2)
        LocalConfig.putInt("readRecordSort", value)
    }

    fun enable(value: Boolean) {
        AppConfig.enableReadRecord = value
    }

    fun elapsed(name: String, start: Long, end: Long) {
        if (end <= start || !AppConfig.enableReadRecord) return
        globalExecutor.execute {
            runCatching {
                appDb.changeShelf("elapsed", name, start, end)
            }.onFailure { AppLog.put("保存阅读记录失败", it) }
        }
    }

    fun delete(name: String) = appDb.readRecordDao.deleteByName(name)
    fun clear() = appDb.readRecordDao.clear()
    fun target(name: String) = appDb.bookDao.findByName(name).firstOrNull()?.readerTarget()
}
