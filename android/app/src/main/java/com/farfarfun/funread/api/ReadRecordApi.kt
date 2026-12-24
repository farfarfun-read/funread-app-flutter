package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.cnCompare
import com.farfarfun.funread.utils.getInt
import com.farfarfun.funread.utils.putInt
import java.text.SimpleDateFormat
import java.util.Locale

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

    fun delete(name: String) = appDb.readRecordDao.deleteByName(name)
    fun clear() = appDb.readRecordDao.clear()
    fun target(name: String) = appDb.bookDao.findByName(name).firstOrNull()?.readerTarget()

    fun search(query: String): String {
        val sort = LocalConfig.getInt("readRecordSort")
        val date = SimpleDateFormat("yyyy-MM-dd", Locale.getDefault())
        val matches = appDb.readRecordDao.search(query)
        val records = if (sort == 1 || sort == 2) matches else {
            matches.sortedWith { a, b -> a.bookName.cnCompare(b.bookName) }
        }
        return renderJson(NativeCore.RECORD_PAGE, mapOf(
            "total" to appDb.readRecordDao.allTime,
            "sort" to sort,
            "records" to records.map {
                mapOf("bookName" to it.bookName, "readTime" to it.readTime,
                    "lastRead" to it.lastRead, "date" to date.format(it.lastRead))
            }
        ))
    }
}
