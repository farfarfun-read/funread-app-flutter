package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.entities.DictRule
import kotlinx.coroutines.flow.Flow


interface DictRuleDao {
    val database: AppDatabase

    val all: List<DictRule> get() = database.rows("DictRule.all", read = Row::readDictRule)

    val enabled: List<DictRule> get() = database.rows("DictRule.enabled", read = Row::readDictRule)

    fun flowAll(): Flow<List<DictRule>> = database.observe("dictRules") { database.rows("DictRule.flowAll", read = Row::readDictRule) }

    fun getByName(name: String): DictRule? = database.first("DictRule.getByName", name, read = Row::readDictRule)

    fun insert(vararg dictRule: DictRule) { database.batch("dictRules.insert", dictRule, ::bindDictRule) }

    fun enable(name: String, value: Boolean) { database.execute("DictRule.enable", value, name) }

    fun upOrder(name: String, value: Int) { database.execute("DictRule.upOrder", value, name) }

    fun edit(original: String, name: String, url: String, show: String) { database.execute("DictRule.edit", name, url, show, original) }

    fun delete(vararg dictRule: DictRule) { database.batch("dictRules.delete", dictRule) { arrayOf(it.name) } }

}
