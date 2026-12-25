package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.DictRule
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

internal fun enableTxtTocRules(rows: List<TxtTocRule>, enabled: Boolean) {
    appDb.runInTransaction {
        rows.forEach { appDb.txtTocRuleDao.enable(it.id, enabled) }
    }
}

internal fun reorderTxtTocRules(changes: Map<TxtTocRule, Int>, renumber: Boolean = false) {
    val dao = appDb.txtTocRuleDao
    applyOrder(changes, renumber, { dao.all }) { row, order -> dao.upOrder(row.id, order) }
}

internal fun enableReplaceRules(rows: List<ReplaceRule>, enabled: Boolean) {
    appDb.runInTransaction {
        rows.forEach { appDb.replaceRuleDao.enable(it.id, enabled) }
    }
}

internal fun reorderReplaceRules(changes: Map<ReplaceRule, Int>, renumber: Boolean = false) {
    val dao = appDb.replaceRuleDao
    applyOrder(changes, renumber, { dao.all }) { row, order -> dao.upOrder(row.id, order) }
}

internal fun enableRssSources(rows: List<RssSource>, enabled: Boolean) {
    appDb.runInTransaction {
        rows.forEach { appDb.rssSourceDao.enable(it.sourceUrl, enabled) }
    }
}

internal fun reorderRssSources(changes: Map<RssSource, Int>, renumber: Boolean = false) {
    val dao = appDb.rssSourceDao
    applyOrder(changes, renumber, { dao.all }) { row, order -> dao.upOrder(row.sourceUrl, order) }
}

internal fun enableDictRules(rows: List<DictRule>, enabled: Boolean) {
    appDb.runInTransaction {
        rows.forEach { appDb.dictRuleDao.enable(it.name, enabled) }
    }
}

internal fun reorderDictRules(changes: Map<DictRule, Int>, renumber: Boolean = false) {
    val dao = appDb.dictRuleDao
    applyOrder(changes, renumber, { dao.all }) { row, order -> dao.upOrder(row.name, order) }
}

private fun <T> applyOrder(
    changes: Map<T, Int>, renumber: Boolean, all: () -> List<T>, write: (T, Int) -> Unit
) {
    appDb.runInTransaction {
        if (renumber) {
            all().forEachIndexed { index, row -> write(row, changes[row] ?: (index + 1)) }
        } else {
            changes.forEach { (row, order) -> write(row, order) }
        }
    }
}
