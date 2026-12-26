package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.entities.ReadRecord
import com.farfarfun.funread.data.entities.ReadRecordShow

interface ReadRecordDao {
    val database: AppDatabase

    val all: List<ReadRecord> get() = database.rows("ReadRecord.all", read = Row::readReadRecord)

    val allShow: List<ReadRecordShow> get() = database.rows("ReadRecord.allShow", read = Row::readReadRecordShow)

    val allTime: Long get() = database.long("ReadRecord.allTime")

    fun search(searchKey: String): List<ReadRecordShow> = database.rows("ReadRecord.search", searchKey, read = Row::readReadRecordShow)

    fun getReadTime(bookName: String): Long? = database.nullableLong("ReadRecord.getReadTime", bookName)

    fun getReadTime(androidId: String, bookName: String): Long? = database.nullableLong("ReadRecord.getReadTimeByAndroidIdAndBookName", androidId, bookName)

    fun insert(vararg readRecord: ReadRecord) { database.batch("readRecord.insert", readRecord, ::bindReadRecord) }

    fun update(vararg record: ReadRecord) { database.batch("readRecord.update", record, ::bindReadRecord) }

    fun delete(vararg record: ReadRecord) { database.batch("readRecord.delete", record) { arrayOf(it.deviceId, it.bookName) } }

    fun clear() { database.execute("ReadRecord.clear") }

    fun deleteByName(bookName: String) { database.execute("ReadRecord.deleteByName", bookName) }
}
