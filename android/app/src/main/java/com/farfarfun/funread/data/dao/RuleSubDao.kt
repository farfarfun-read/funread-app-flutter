package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.entities.RuleSub

interface RuleSubDao {
    val database: AppDatabase

    val all: List<RuleSub> get() = database.rows("RuleSub.all", read = Row::readRuleSub)

    fun get(id: Long): RuleSub? = database.first("RuleSub.get", id, read = Row::readRuleSub)

    fun insert(vararg ruleSub: RuleSub) { database.batch("ruleSubs.insert", ruleSub, ::bindRuleSub) }

    fun delete(vararg ruleSub: RuleSub) { database.batch("ruleSubs.delete", ruleSub) { arrayOf(it.id) } }
}
