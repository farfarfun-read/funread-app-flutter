package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.entities.BookGroup
import com.farfarfun.funread.help.book.unusedGroup
import kotlinx.coroutines.flow.Flow

interface BookGroupDao {
    val database: AppDatabase

    fun getByID(id: Long): BookGroup? = database.first("BookGroup.getByID", id, read = Row::readBookGroup)

    fun getByName(groupName: String): BookGroup? = database.first("BookGroup.getByName", groupName, read = Row::readBookGroup)

    fun flowAll(): Flow<List<BookGroup>> = database.observe("book_groups") { database.rows("BookGroup.flowAll", read = Row::readBookGroup) }

    val show: Flow<List<BookGroup>> get() = database.observe("books", "book_groups") { database.rows("BookGroup.show", read = Row::readBookGroup) }

    fun flowSelect(): Flow<List<BookGroup>> = database.observe("book_groups") { database.rows("BookGroup.flowSelect", read = Row::readBookGroup) }

    val idsSum: Long get() = database.long("BookGroup.idsSum")

    val maxOrder: Int get() = database.int("BookGroup.maxOrder")

    val all: List<BookGroup> get() = database.rows("BookGroup.all", read = Row::readBookGroup)

    val canAddGroup: Boolean get() = database.boolean("BookGroup.canAddGroup")

    fun enableGroup(groupId: Long) { database.execute("BookGroup.enableGroup", groupId) }

    fun getGroupNames(id: Long): List<String> = database.rows("BookGroup.getGroupNames", id, read = Row::text)

    fun insert(vararg bookGroup: BookGroup) { database.batch("book_groups.insert", bookGroup, ::bindBookGroup) }

    fun update(vararg bookGroup: BookGroup) { database.batch("book_groups.update", bookGroup, ::bindBookGroup) }

    fun delete(vararg bookGroup: BookGroup) { database.batch("book_groups.delete", bookGroup) { arrayOf(it.groupId) } }

    fun isInRules(id: Long): Boolean {
        if (id < 0) {
            return true
        }
        return id and (id - 1) == 0L
    }

    fun getUnusedId(): Long = unusedGroup(idsSum)
}
