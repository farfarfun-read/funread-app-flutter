package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.utils.cnCompare
import com.farfarfun.funread.utils.splitNotBlank
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map

interface BookSourceDao {
    val database: AppDatabase

    fun flowAll(): Flow<List<BookSourcePart>> = database.observe("book_sources") { database.rows("BookSource.flowAll", read = Row::readBookSourcePart) }

    fun flowSearch(searchKey: String): Flow<List<BookSourcePart>> = database.observe("book_sources") { database.rows("BookSource.flowSearch", searchKey, searchKey, searchKey, searchKey, read = Row::readBookSourcePart) }

    fun search(searchKey: String): List<BookSource> = database.rows("BookSource.search", searchKey, searchKey, searchKey, searchKey, read = Row::readBookSource)

    fun flowSearchEnabled(searchKey: String): Flow<List<BookSourcePart>> = database.observe("book_sources") { database.rows("BookSource.flowSearchEnabled", searchKey, searchKey, searchKey, searchKey, read = Row::readBookSourcePart) }

    fun flowGroupSearch(searchKey: String): Flow<List<BookSourcePart>> = database.observe("book_sources") { database.rows("BookSource.flowGroupSearch", searchKey, searchKey, searchKey, searchKey, read = Row::readBookSourcePart) }

    fun groupSearch(searchKey: String): List<BookSource> = database.rows("BookSource.groupSearch", searchKey, searchKey, searchKey, searchKey, read = Row::readBookSource)

    fun flowEnabled(): Flow<List<BookSourcePart>> = database.observe("book_sources") { database.rows("BookSource.flowEnabled", read = Row::readBookSourcePart) }

    fun flowDisabled(): Flow<List<BookSourcePart>> = database.observe("book_sources") { database.rows("BookSource.flowDisabled", read = Row::readBookSourcePart) }

    fun flowExplore(): Flow<List<BookSourcePart>> = database.observe("book_sources") { database.rows("BookSource.flowExplore", read = Row::readBookSourcePart) }

    fun flowLogin(): Flow<List<BookSourcePart>> = database.observe("book_sources") { database.rows("BookSource.flowLogin", read = Row::readBookSourcePart) }

    fun flowNoGroup(): Flow<List<BookSourcePart>> = database.observe("book_sources") { database.rows("BookSource.flowNoGroup", read = Row::readBookSourcePart) }

    fun flowEnabledExplore(): Flow<List<BookSourcePart>> = database.observe("book_sources") { database.rows("BookSource.flowEnabledExplore", read = Row::readBookSourcePart) }

    fun flowDisabledExplore(): Flow<List<BookSourcePart>> = database.observe("book_sources") { database.rows("BookSource.flowDisabledExplore", read = Row::readBookSourcePart) }

    fun flowExplore(key: String): Flow<List<BookSourcePart>> = database.observe("book_sources") { database.rows("BookSource.flowExploreByKey", key, key, read = Row::readBookSourcePart) }

    fun flowGroupExplore(key: String): Flow<List<BookSourcePart>> = database.observe("book_sources") { database.rows("BookSource.flowGroupExplore", key, key, key, key, read = Row::readBookSourcePart) }

    fun flowGroupsUnProcessed(): Flow<List<String>> = database.observe("book_sources") { database.rows("BookSource.flowGroupsUnProcessed", read = Row::text) }

    fun flowEnabledGroupsUnProcessed(): Flow<List<String>> = database.observe("book_sources") { database.rows("BookSource.flowEnabledGroupsUnProcessed", read = Row::text) }

    fun flowExploreGroupsUnProcessed(): Flow<List<String>> = database.observe("book_sources") { database.rows("BookSource.flowExploreGroupsUnProcessed", read = Row::text) }

    fun getByGroup(group: String): List<BookSource> = database.rows("BookSource.getByGroup", group, read = Row::readBookSource)

    fun getEnabledByGroup(group: String): List<BookSource> = database.rows("BookSource.getEnabledByGroup", group, group, group, group, read = Row::readBookSource)

    fun getEnabledPartByGroup(group: String): List<BookSourcePart> = database.rows("BookSource.getEnabledPartByGroup", group, group, group, group, read = Row::readBookSourcePart)

    fun getEnabledByType(type: Int): List<BookSource> = database.rows("BookSource.getEnabledByType", type, read = Row::readBookSource)

    fun getBookSourceAddBook(baseUrl: String): BookSource? = database.first("BookSource.getBookSourceAddBook", baseUrl, read = Row::readBookSource)

    val hasBookUrlPattern: List<BookSourcePart> get() = database.rows("BookSource.hasBookUrlPattern", read = Row::readBookSourcePart)

    val noGroup: List<BookSource> get() = database.rows("BookSource.noGroup", read = Row::readBookSource)

    val all: List<BookSource> get() = database.rows("BookSource.all", read = Row::readBookSource)

    val allPart: List<BookSourcePart> get() = database.rows("BookSource.allPart", read = Row::readBookSourcePart)

    val allEnabled: List<BookSource> get() = database.rows("BookSource.allEnabled", read = Row::readBookSource)

    val allEnabledPart: List<BookSourcePart> get() = database.rows("BookSource.allEnabledPart", read = Row::readBookSourcePart)

    val allDisabled: List<BookSource> get() = database.rows("BookSource.allDisabled", read = Row::readBookSource)

    val allNoGroup: List<BookSource> get() = database.rows("BookSource.allNoGroup", read = Row::readBookSource)

    val allEnabledExplore: List<BookSource> get() = database.rows("BookSource.allEnabledExplore", read = Row::readBookSource)

    val allDisabledExplore: List<BookSource> get() = database.rows("BookSource.allDisabledExplore", read = Row::readBookSource)

    val allLogin: List<BookSource> get() = database.rows("BookSource.allLogin", read = Row::readBookSource)

    val allTextEnabledPart: List<BookSourcePart> get() = database.rows("BookSource.allTextEnabledPart", read = Row::readBookSourcePart)

    val allGroupsUnProcessed: List<String> get() = database.rows("BookSource.allGroupsUnProcessed", read = Row::text)

    val allEnabledGroupsUnProcessed: List<String> get() = database.rows("BookSource.allEnabledGroupsUnProcessed", read = Row::text)

    fun getBookSource(key: String): BookSource? = database.first("BookSource.getBookSource", key, read = Row::readBookSource)

    fun getBookSourcePart(key: String): BookSourcePart? = database.first("BookSource.getBookSourcePart", key, read = Row::readBookSourcePart)

    fun getBookSourceParts(urls: List<String>): List<BookSourcePart> = database.rows("BookSource.getBookSourceParts", *urls.toTypedArray(), read = Row::readBookSourcePart)

    fun allCount(): Int = database.int("BookSource.allCount")

    fun has(key: String): Boolean = database.boolean("BookSource.has", key)

    fun insert(vararg bookSource: BookSource) { database.batch("book_sources.insert", bookSource, ::bindBookSource) }

    fun update(vararg bookSource: BookSource) { database.batch("book_sources.update", bookSource, ::bindBookSource) }

    fun delete(vararg bookSource: BookSource) { database.batch("book_sources.delete", bookSource) { arrayOf(it.bookSourceUrl) } }

    fun delete(key: String) { database.execute("BookSource.delete", key) }

    fun delete(bookSources: List<BookSourcePart>): Unit = database.runInTransaction {
        for (bs in bookSources) {
            delete(bs.bookSourceUrl)
        }
    }

    val minOrder: Int get() = database.int("BookSource.minOrder")

    val maxOrder: Int get() = database.int("BookSource.maxOrder")

    val hasDuplicateOrder: Boolean get() = database.boolean("BookSource.hasDuplicateOrder")

    fun saveValidation(url: String, groups: String?, notes: String?, elapsed: Long) { database.execute("BookSource.saveValidation", groups, notes, elapsed, url) }

    fun enable(bookSourceUrl: String, enable: Boolean) { database.execute("BookSource.enable", enable, bookSourceUrl) }

    fun enable(enable: Boolean, bookSources: List<BookSourcePart>): Unit = database.runInTransaction {
        for (bs in bookSources) {
            enable(bs.bookSourceUrl, enable)
        }
    }

    fun enableExplore(bookSourceUrl: String, enable: Boolean) { database.execute("BookSource.enableExplore", enable, bookSourceUrl) }

    fun enableExplore(enable: Boolean, bookSources: List<BookSourcePart>): Unit = database.runInTransaction {
        for (bs in bookSources) {
            enableExplore(bs.bookSourceUrl, enable)
        }
    }

    fun upOrder(bookSourceUrl: String, customOrder: Int) { database.execute("BookSource.upOrder", customOrder, bookSourceUrl) }

    fun upOrder(bookSources: List<BookSourcePart>): Unit = database.runInTransaction {
        for (bs in bookSources) {
            upOrder(bs.bookSourceUrl, bs.customOrder)
        }
    }

    fun upOrder(bookSource: BookSourcePart) {
        upOrder(bookSource.bookSourceUrl, bookSource.customOrder)
    }

    fun upGroup(bookSourceUrl: String, bookSourceGroup: String) { database.execute("BookSource.upGroup", bookSourceGroup, bookSourceUrl) }

    fun upGroup(bookSources: List<BookSourcePart>): Unit = database.runInTransaction {
        for (bs in bookSources) {
            bs.bookSourceGroup?.let { upGroup(bs.bookSourceUrl, it) }
        }
    }

    private fun dealGroups(list: List<String>): List<String> {
        val groups = linkedSetOf<String>()
        list.forEach {
            it.splitNotBlank(AppPattern.splitGroupRegex).forEach { group ->
                groups.add(group)
            }
        }
        return groups.sortedWith { o1, o2 ->
            o1.cnCompare(o2)
        }
    }

    fun allGroups(): List<String> = dealGroups(allGroupsUnProcessed)

    fun allEnabledGroups(): List<String> = dealGroups(allEnabledGroupsUnProcessed)

    fun flowGroups(): Flow<List<String>> {
        return flowGroupsUnProcessed().map { list ->
            dealGroups(list)
        }.flowOn(IO)
    }

    fun flowExploreGroups(): Flow<List<String>> {
        return flowExploreGroupsUnProcessed().map { list ->
            dealGroups(list)
        }.flowOn(IO)
    }

    fun flowEnabledGroups(): Flow<List<String>> {
        return flowEnabledGroupsUnProcessed().map { list ->
            dealGroups(list)
        }.flowOn(IO)
    }
}
