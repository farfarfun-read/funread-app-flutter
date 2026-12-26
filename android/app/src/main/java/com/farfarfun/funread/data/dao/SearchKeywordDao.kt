package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.entities.SearchKeyword
import kotlinx.coroutines.flow.Flow


interface SearchKeywordDao {
    val database: AppDatabase

    val all: List<SearchKeyword> get() = database.rows("SearchKeyword.all", read = Row::readSearchKeyword)

    fun flowByUsage(): Flow<List<SearchKeyword>> = database.observe("search_keywords") { database.rows("SearchKeyword.flowByUsage", read = Row::readSearchKeyword) }

    fun flowByTime(): Flow<List<SearchKeyword>> = database.observe("search_keywords") { database.rows("SearchKeyword.flowByTime", read = Row::readSearchKeyword) }

    fun flowSearch(key: String): Flow<List<SearchKeyword>> = database.observe("search_keywords") { database.rows("SearchKeyword.flowSearch", key, read = Row::readSearchKeyword) }

    fun get(key: String): SearchKeyword? = database.first("SearchKeyword.get", key, read = Row::readSearchKeyword)

    fun insert(vararg keywords: SearchKeyword) { database.batch("search_keywords.insert", keywords, ::bindSearchKeyword) }

    fun update(vararg keywords: SearchKeyword) { database.batch("search_keywords.update", keywords, ::bindSearchKeyword) }

    fun delete(vararg keywords: SearchKeyword) { database.batch("search_keywords.delete", keywords) { arrayOf(it.word) } }

    fun deleteAll() { database.execute("SearchKeyword.deleteAll") }

}
