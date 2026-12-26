package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.entities.HttpTTS
import kotlinx.coroutines.flow.Flow

interface HttpTTSDao {
    val database: AppDatabase

    val all: List<HttpTTS> get() = database.rows("HttpTTS.all", read = Row::readHttpTTS)

    fun flowAll(): Flow<List<HttpTTS>> = database.observe("httpTTS") { database.rows("HttpTTS.flowAll", read = Row::readHttpTTS) }

    val count: Int get() = database.int("HttpTTS.count")

    fun get(id: Long): HttpTTS? = database.first("HttpTTS.get", id, read = Row::readHttpTTS)

    fun getName(id: Long): String? = database.text("HttpTTS.getName", id)

    fun insert(vararg httpTTS: HttpTTS) { database.batch("httpTTS.insert", httpTTS, ::bindHttpTTS) }

    fun delete(vararg httpTTS: HttpTTS) { database.batch("httpTTS.delete", httpTTS) { arrayOf(it.id) } }

    fun update(vararg httpTTS: HttpTTS) { database.batch("httpTTS.update", httpTTS, ::bindHttpTTS) }

    fun deleteDefault() { database.execute("HttpTTS.deleteDefault") }
}
