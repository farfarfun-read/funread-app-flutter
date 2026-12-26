package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.DictRule
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.data.entities.TxtTocRule
import com.farfarfun.funread.model.renumberOrders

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

internal fun moveBookSelection(rows: List<BookSourcePart>, top: Boolean) {
    withBookSelection(rows) { current ->
        moveBookSources(current.map { it.bookSourceUrl }, IntArray(current.size) { current[it].customOrder }, top)
    }
}

internal fun reorderBookSources(changes: Map<BookSourcePart, Int>) {
    withBookSelection(changes.keys) { current ->
        changes.entries.zip(current).forEach { (entry, row) ->
            check(row.customOrder == entry.key.customOrder) { "书源排序已变更，请重新排序" }
            appDb.bookSourceDao.upOrder(row.bookSourceUrl, entry.value)
            appDb.searchBookDao.upOrder(row.bookSourceUrl, entry.value)
        }
    }
}

internal fun moveRssSources(sources: Array<out RssSource>, top: Boolean) {
    val dao = appDb.rssSourceDao
    appDb.runInTransaction {
        val current = currentRssSelection(sources.asList())
        val next = edgeOrders(IntArray(current.size) { current[it].customOrder },
            if (top) dao.minOrder else dao.maxOrder, top, OrderMode.Source)
        current.forEachIndexed { index, source -> dao.upOrder(source.sourceUrl, next[index]) }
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
        val current = currentReplacementSelection(rules)
        val next = edgeOrders(IntArray(current.size), if (top) dao.minOrder else dao.maxOrder, top, mode)
        current.forEachIndexed { index, rule -> dao.upOrder(rule.id, next[index]) }
    }
    ContentRules.invalidate()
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
        currentReplacementSelection(rows).forEach { appDb.replaceRuleDao.enable(it.id, enabled) }
    }
    ContentRules.invalidate()
}

internal fun reorderReplaceRules(changes: Map<ReplaceRule, Int>, renumber: Boolean = false) {
    val dao = appDb.replaceRuleDao
    applyOrder(changes, renumber, { dao.all }, validate = {
        // A content edit alone does not invalidate a narrow order update.
        val stored = changes.keys.map { it.id }.chunked(900)
            .flatMap { dao.findByIds(*it.toLongArray()) }.associateBy { it.id }
        for ((rule, target) in changes) {
            val current = stored[rule.id]
            check(current != null && (rule.order == target || current.order == rule.order)) {
                "规则排序已变更，请重新排序"
            }
        }
    }) { row, order -> dao.upOrder(row.id, order) }
    ContentRules.invalidate()
}

internal fun enableRssSources(rows: List<RssSource>, enabled: Boolean) {
    appDb.runInTransaction {
        currentRssSelection(rows).forEach { appDb.rssSourceDao.enable(it.sourceUrl, enabled) }
    }
}

internal fun reorderRssSources(changes: Map<RssSource, Int>, renumber: Boolean = false) {
    val dao = appDb.rssSourceDao
    applyOrder(changes, renumber, { dao.all }, validate = {
        val current = currentRssSelection(changes.keys)
        changes.entries.zip(current).forEach { (entry, row) ->
            check(entry.key.customOrder == entry.value || row.customOrder == entry.key.customOrder) {
                "订阅源排序已变更，请重新排序"
            }
        }
    }) { row, order -> dao.upOrder(row.sourceUrl, order) }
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
    changes: Map<T, Int>, renumber: Boolean, all: () -> List<T>, validate: () -> Unit = {}, write: (T, Int) -> Unit
) {
    appDb.runInTransaction {
        validate()
        if (renumber) {
            val current = all()
            val next = renumberOrders(current, changes)
            current.forEachIndexed { index, row -> write(row, next[index]) }
        } else {
            changes.forEach { (row, order) -> write(row, order) }
        }
    }
}
