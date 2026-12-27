package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.entities.ReplaceRule

interface ReplaceRuleDao {
    val database: AppDatabase

    val maxOrder: Int get() = database.int("ReplaceRule.maxOrder")

    val all: List<ReplaceRule> get() = database.rows("ReplaceRule.all", read = Row::readReplaceRule)

    val allEnabled: List<ReplaceRule> get() = database.rows("ReplaceRule.allEnabled", read = Row::readReplaceRule)

    fun findById(id: Long): ReplaceRule? = database.first("ReplaceRule.findById", id, read = Row::readReplaceRule)

    fun findByIds(vararg ids: Long): List<ReplaceRule> = database.rows("ReplaceRule.findByIds", *ids.toTypedArray(), read = Row::readReplaceRule)

    fun findEnabledByScope(name: String, origin: String): List<ReplaceRule> = database.rows("ReplaceRule.findEnabledByScope", name, origin, name, origin, read = Row::readReplaceRule)

    fun getByGroup(group: String): List<ReplaceRule> = database.rows("ReplaceRule.getByGroup", group, read = Row::readReplaceRule)

    val noGroup: List<ReplaceRule> get() = database.rows("ReplaceRule.noGroup", read = Row::readReplaceRule)

    val summary: Int get() = database.int("ReplaceRule.summary")

    fun enableAll(enable: Boolean) { database.execute("ReplaceRule.enableAll", enable) }

    fun insert(vararg replaceRule: ReplaceRule): List<Long> = database.batch("replace_rules.insert", replaceRule, ::bindReplaceRule)

    fun enable(key: Long, value: Boolean) { database.execute("ReplaceRule.enable", value, key) }

    fun upOrder(key: Long, value: Int) { database.execute("ReplaceRule.upOrder", value, key) }

    fun upGroup(key: Long, value: String) { database.execute("ReplaceRule.upGroup", value, key) }

    fun update(vararg replaceRules: ReplaceRule) { database.batch("replace_rules.update", replaceRules, ::bindReplaceRule) }

    fun delete(vararg replaceRules: ReplaceRule) { database.batch("replace_rules.delete", replaceRules) { arrayOf(it.id) } }
}
