package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.entities.KeyboardAssist
import kotlinx.coroutines.flow.Flow

interface KeyboardAssistsDao {
    val database: AppDatabase

    val all: List<KeyboardAssist> get() = database.rows("KeyboardAssists.all", read = Row::readKeyboardAssist)

    fun getByType(type: Int): List<KeyboardAssist> = database.rows("KeyboardAssists.getByType", type, read = Row::readKeyboardAssist)

    val flowAll: Flow<List<KeyboardAssist>> get() = database.observe("keyboardAssists") { database.rows("KeyboardAssists.flowAll", read = Row::readKeyboardAssist) }

    fun flowByType(type: Int): Flow<List<KeyboardAssist>> = database.observe("keyboardAssists") { database.rows("KeyboardAssists.flowByType", type, read = Row::readKeyboardAssist) }

    val maxSerialNo: Int get() = database.int("KeyboardAssists.maxSerialNo")

    fun insert(vararg keyboardAssist: KeyboardAssist) { database.batch("keyboardAssists.insert", keyboardAssist, ::bindKeyboardAssist) }

    fun update(vararg keyboardAssist: KeyboardAssist) { database.batch("keyboardAssists.update", keyboardAssist, ::bindKeyboardAssist) }

    fun delete(vararg keyboardAssist: KeyboardAssist) { database.batch("keyboardAssists.delete", keyboardAssist) { arrayOf(it.type, it.key) } }

}
