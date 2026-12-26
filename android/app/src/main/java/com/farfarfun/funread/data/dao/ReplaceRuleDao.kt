package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.utils.cnCompare
import com.farfarfun.funread.utils.splitNotBlank
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map


interface ReplaceRuleDao {
    val database: AppDatabase

    fun flowAll(): Flow<List<ReplaceRule>> = database.observe("replace_rules") { database.rows("ReplaceRule.flowAll", read = Row::readReplaceRule) }

    fun flowSearch(key: String): Flow<List<ReplaceRule>> = database.observe("replace_rules") { database.rows("ReplaceRule.flowSearch", key, key, read = Row::readReplaceRule) }

    fun flowGroupSearch(key: String): Flow<List<ReplaceRule>> = database.observe("replace_rules") { database.rows("ReplaceRule.flowGroupSearch", key, read = Row::readReplaceRule) }

    fun flowGroupsUnProcessed(): Flow<List<String>> = database.observe("replace_rules") { database.rows("ReplaceRule.flowGroupsUnProcessed", read = Row::text) }

    fun flowNoGroup(): Flow<List<ReplaceRule>> = database.observe("replace_rules") { database.rows("ReplaceRule.flowNoGroup", read = Row::readReplaceRule) }

    val minOrder: Int get() = database.int("ReplaceRule.minOrder")

    val maxOrder: Int get() = database.int("ReplaceRule.maxOrder")

    val all: List<ReplaceRule> get() = database.rows("ReplaceRule.all", read = Row::readReplaceRule)

    val allGroupsUnProcessed: List<String> get() = database.rows("ReplaceRule.allGroupsUnProcessed", read = Row::text)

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

    fun flowGroups(): Flow<List<String>> {
        return flowGroupsUnProcessed().map { list ->
            dealGroups(list)
        }.flowOn(IO)
    }
}
