package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.data.entities.TxtTocRule

internal enum class OrderMode { Source, Selection, ReplaceBatch }

internal fun moveBookSources(urls: List<String>, orders: IntArray, top: Boolean): IntArray {
    require(urls.size == orders.size)
    val dao = appDb.bookSourceDao
    return appDb.runInTransaction(java.util.concurrent.Callable {
        val next = edgeOrders(orders, if (top) dao.minOrder else dao.maxOrder, top, OrderMode.Source)
        urls.forEachIndexed { index, url ->
            dao.upOrder(url, next[index])
            appDb.searchBookDao.upOrder(url, next[index])
        }
        next
    })
}

internal fun moveRssSources(sources: Array<out RssSource>, top: Boolean) {
    val dao = appDb.rssSourceDao
    appDb.runInTransaction {
        val next = edgeOrders(IntArray(sources.size) { sources[it].customOrder },
            if (top) dao.minOrder else dao.maxOrder, top, OrderMode.Source)
        sources.forEachIndexed { index, source -> dao.upOrder(source.sourceUrl, next[index]) }
    }
}

internal fun moveTocRules(rules: Array<out TxtTocRule>, top: Boolean) {
    val dao = appDb.txtTocRuleDao
    appDb.runInTransaction {
        val next = edgeOrders(IntArray(rules.size), if (top) dao.minOrder else dao.maxOrder, top, OrderMode.Selection)
        rules.forEachIndexed { index, rule -> dao.upOrder(rule.id, next[index]) }
    }
}

internal fun moveReplaceRules(rules: List<ReplaceRule>, top: Boolean, mode: OrderMode) {
    val dao = appDb.replaceRuleDao
    appDb.runInTransaction {
        val next = edgeOrders(IntArray(rules.size), if (top) dao.minOrder else dao.maxOrder, top, mode)
        rules.forEachIndexed { index, rule -> dao.upOrder(rule.id, next[index]) }
    }
}
