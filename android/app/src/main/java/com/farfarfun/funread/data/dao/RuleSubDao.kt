package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.entities.RuleSub
import kotlinx.coroutines.flow.Flow

interface RuleSubDao {
    val database: AppDatabase

    val all: List<RuleSub> get() = database.rows("RuleSub.all", read = Row::readRuleSub)

    fun flowAll(): Flow<List<RuleSub>> = database.observe("ruleSubs") { database.rows("RuleSub.flowAll", read = Row::readRuleSub) }

    val maxOrder: Int get() = database.int("RuleSub.maxOrder")

    fun findByUrl(url: String): RuleSub? = database.first("RuleSub.findByUrl", url, read = Row::readRuleSub)

    fun get(id: Long): RuleSub? = database.first("RuleSub.get", id, read = Row::readRuleSub)

    fun upOrder(id: Long, order: Int) { database.execute("RuleSub.upOrder", order, id) }

    fun insert(vararg ruleSub: RuleSub) { database.batch("ruleSubs.insert", ruleSub, ::bindRuleSub) }

    fun delete(vararg ruleSub: RuleSub) { database.batch("ruleSubs.delete", ruleSub) { arrayOf(it.id) } }

    fun update(vararg ruleSub: RuleSub) { database.batch("ruleSubs.update", ruleSub, ::bindRuleSub) }
}
