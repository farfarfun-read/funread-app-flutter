package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.data.entities.DictRule
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.data.entities.TxtTocRule

internal enum class OrderMode { Source, Selection, ReplaceBatch }

internal fun moveBookSelection(rows: List<BookSourcePart>, top: Boolean) {
    withBookSelection(rows) { current ->
        appDb.changeRules("moveBooks", current.map { it.bookSourceUrl }, current.map { it.customOrder }, top)
    }
}

internal fun reorderBookSources(changes: Map<BookSourcePart, Int>) {
    withBookSelection(changes.keys) { current ->
        appDb.changeRules("orderBooks", changes.entries.zip(current) { entry, row ->
            check(row.customOrder == entry.key.customOrder) { "书源排序已变更，请重新排序" }
            arrayOf<Any?>(row.bookSourceUrl, entry.value)
        })
    }
}

internal fun moveRssSources(sources: Array<out RssSource>, top: Boolean) {
    appDb.runInTransaction {
        val rows = currentRssSelection(sources.asList())
        appDb.changeRules("moveRss", rows.map { it.sourceUrl }, rows.map { it.customOrder }, top)
    }
}

internal fun moveTocRules(rules: Array<out TxtTocRule>, top: Boolean) {
    appDb.changeRules("moveToc", rules.map { it.id }, top, OrderMode.Selection.ordinal)
}

internal fun moveReplaceRules(rules: List<ReplaceRule>, top: Boolean, mode: OrderMode) {
    appDb.runInTransaction {
        appDb.changeRules("moveReplacements", currentReplacementSelection(rules).map { it.id }, top, mode.ordinal)
    }
    ContentRules.invalidate()
}

internal fun enableTxtTocRules(rows: List<TxtTocRule>, enabled: Boolean) {
    appDb.batch("TxtTocRule.enable", rows.toTypedArray()) { arrayOf<Any?>(enabled, it.id) }
}

internal fun reorderTxtTocRules(changes: Map<TxtTocRule, Int>, renumber: Boolean = false) {
    appDb.changeRules("orderToc", changes.map { (row, order) -> arrayOf<Any?>(row.id, order) }, renumber)
}

internal fun enableReplaceRules(rows: List<ReplaceRule>, enabled: Boolean) {
    appDb.runInTransaction {
        appDb.batch("ReplaceRule.enable", currentReplacementSelection(rows).toTypedArray()) { arrayOf<Any?>(enabled, it.id) }
    }
    ContentRules.invalidate()
}

internal fun reorderReplaceRules(changes: Map<ReplaceRule, Int>, renumber: Boolean = false) {
    appDb.changeRules("orderReplacements", changes.map { (row, target) -> arrayOf<Any?>(row.id, row.order, target) }, renumber)
    ContentRules.invalidate()
}

internal fun enableRssSources(rows: List<RssSource>, enabled: Boolean) {
    appDb.runInTransaction {
        appDb.batch("RssSource.enable", currentRssSelection(rows).toTypedArray()) { arrayOf<Any?>(enabled, it.sourceUrl) }
    }
}

internal fun reorderRssSources(changes: Map<RssSource, Int>, renumber: Boolean = false) {
    appDb.runInTransaction {
        val current = currentRssSelection(changes.keys)
        appDb.changeRules("orderRss", changes.entries.zip(current) { entry, row ->
            check(entry.key.customOrder == entry.value || row.customOrder == entry.key.customOrder) {
                "订阅源排序已变更，请重新排序"
            }
            arrayOf<Any?>(row.sourceUrl, entry.value)
        }, renumber)
    }
}

internal fun enableDictRules(rows: List<DictRule>, enabled: Boolean) {
    appDb.batch("DictRule.enable", rows.toTypedArray()) { arrayOf<Any?>(enabled, it.name) }
}

internal fun reorderDictRules(changes: Map<DictRule, Int>, renumber: Boolean = false) {
    appDb.changeRules("orderDict", changes.map { (row, order) -> arrayOf<Any?>(row.name, order) }, renumber)
}
