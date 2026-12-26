package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.model.NativeCore

internal fun moveSubscription(ids: List<Long>, id: Long, target: Long) {
    appDb.runInTransaction {
        val rows = ruleSubscriptions()
        check(rows.map { it.id } == ids) { "规则订阅排序已变更，请重试" }
        val orders = IntArray(rows.size) { rows[it].customOrder }
        val from = ids.indexOf(id)
        val to = ids.indexOf(target)
        require(from >= 0 && to >= 0)
        if (from == to) return@runInTransaction
        val moved = checkNotNull(NativeCore.moveOrders(orders, from, to, sourceDirection = 1))
        rows.forEachIndexed { index, row ->
            if (orders[index] != moved[index]) appDb.ruleSubDao.upOrder(row.id, moved[index])
        }
    }
}
