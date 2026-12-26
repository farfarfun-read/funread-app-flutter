package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.entities.RssReadRecord

interface RssReadRecordDao {
    val database: AppDatabase

    fun insertRecord(vararg rssReadRecord: RssReadRecord) { database.batch("rssReadRecords.insertIgnore", rssReadRecord, ::bindRssReadRecord) }

    fun getRecords(): List<RssReadRecord> = database.rows("RssReadRecord.getRecords", read = Row::readRssReadRecord)

    val countRecords: Int get() = database.int("RssReadRecord.countRecords")

    fun deleteAllRecord() { database.execute("RssReadRecord.deleteAllRecord") }

}
