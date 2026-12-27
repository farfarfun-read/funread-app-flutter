package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.entities.DictRule

interface DictRuleDao {
    val database: AppDatabase

    val all: List<DictRule> get() = database.rows("DictRule.all", read = Row::readDictRule)

    val enabled: List<DictRule> get() = database.rows("DictRule.enabled", read = Row::readDictRule)

    fun getByName(name: String): DictRule? = database.first("DictRule.getByName", name, read = Row::readDictRule)

    fun insert(vararg dictRule: DictRule) { database.batch("dictRules.insert", dictRule, ::bindDictRule) }

    fun enable(name: String, value: Boolean) { database.execute("DictRule.enable", value, name) }

    fun delete(vararg dictRule: DictRule) { database.batch("dictRules.delete", dictRule) { arrayOf(it.name) } }

}
