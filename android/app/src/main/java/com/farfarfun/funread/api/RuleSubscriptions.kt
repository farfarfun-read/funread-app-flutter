package com.farfarfun.funread.api

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.R
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.RuleSub
import java.util.concurrent.Callable

internal fun ruleSubscriptionChanges() = appDb.ruleSubDao.flowAll()
internal fun ruleSubscriptions() = appDb.ruleSubDao.all

internal fun currentSubscription(before: RuleSub): RuleSub {
    val row = appDb.ruleSubDao.get(before.id)
    check(row != null && row.name == before.name && row.url == before.url && row.type == before.type) {
        "规则订阅已变更，请重新打开"
    }
    return row
}

internal fun saveSubscription(before: RuleSub?, name: String, url: String, type: Int): RuleSub {
    require(type in 0..2)
    return appDb.runInTransaction(Callable {
        val dao = appDb.ruleSubDao
        val current = before?.let(::currentSubscription)
        val duplicate = dao.findByUrl(url)
        require(duplicate == null || duplicate.id == current?.id) {
            "${appCtx.getString(R.string.url_already)}(${duplicate?.name})"
        }
        val saved = if (current == null) {
            var id = System.currentTimeMillis()
            while (dao.get(id) != null) id++
            RuleSub(id, name, url, type, dao.maxOrder + 1).also { dao.insert(it) }
        } else {
            current.copy(name = name, url = url, type = type).also { dao.update(it) }
        }
        saved
    })
}

internal fun deleteSubscription(before: RuleSub) {
    appDb.runInTransaction { appDb.ruleSubDao.delete(currentSubscription(before)) }
}

internal fun reorderSubscriptions(orders: Map<Long, Int>) {
    appDb.runInTransaction {
        orders.forEach { (id, order) -> appDb.ruleSubDao.upOrder(id, order) }
    }
}
