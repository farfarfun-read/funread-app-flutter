package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.RssReadRecord

internal object RssHistoryApi {
    private val dao get() = appDb.rssReadRecordDao

    data class Row(val title: String?, val record: String)

    fun record(link: String, title: String) {
        dao.insertRecord(RssReadRecord(record = link, title = title, readTime = System.currentTimeMillis()))
    }

    fun rows() = dao.getRecords().map { Row(it.title, it.record) }
    fun count() = dao.countRecords
    fun clear() = dao.deleteAllRecord()
}
