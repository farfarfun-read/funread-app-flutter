package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.entities.KeyboardAssist

interface KeyboardAssistsDao {
    val database: AppDatabase

    val all: List<KeyboardAssist> get() = database.rows("KeyboardAssists.all", read = Row::readKeyboardAssist)

    fun insert(vararg keyboardAssist: KeyboardAssist) { database.batch("keyboardAssists.insert", keyboardAssist, ::bindKeyboardAssist) }
}
