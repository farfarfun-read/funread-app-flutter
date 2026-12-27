package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.entities.TxtTocRule
import kotlinx.coroutines.flow.Flow

interface TxtTocRuleDao {
    val database: AppDatabase

    fun observeAll(): Flow<List<TxtTocRule>> = database.observe("txtTocRules") { database.rows("TxtTocRule.observeAll", read = Row::readTxtTocRule) }

    val all: List<TxtTocRule> get() = database.rows("TxtTocRule.all", read = Row::readTxtTocRule)

    val enabled: List<TxtTocRule> get() = database.rows("TxtTocRule.enabled", read = Row::readTxtTocRule)

    val disabled: List<TxtTocRule> get() = database.rows("TxtTocRule.disabled", read = Row::readTxtTocRule)

    val count: Int get() = database.int("TxtTocRule.count")

    fun get(id: Long): TxtTocRule? = database.first("TxtTocRule.get", id, read = Row::readTxtTocRule)

    fun insert(vararg rule: TxtTocRule) { database.batch("txtTocRules.insert", rule, ::bindTxtTocRule) }

    fun update(vararg rule: TxtTocRule) { database.batch("txtTocRules.updateReplace", rule, ::bindTxtTocRule) }

    fun edit(id: Long, name: String, rule: String, example: String?) { database.execute("TxtTocRule.edit", name, rule, example, id) }

    fun delete(vararg rule: TxtTocRule) { database.batch("txtTocRules.delete", rule) { arrayOf(it.id) } }

    fun deleteDefault() { database.execute("TxtTocRule.deleteDefault") }
}
