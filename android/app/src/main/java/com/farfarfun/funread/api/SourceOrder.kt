package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.data.entities.RssSource

internal enum class OrderMode { Source, Selection, ReplaceBatch }

internal fun moveBookSelection(rows: List<BookSourcePart>, top: Boolean) {
    appDb.changeRules("moveBooks", rows, top)
}

internal fun reorderBookSources(changes: Map<BookSourcePart, Int>) {
    appDb.changeRules("orderBooks", changes.keys, changes.values, false)
}

internal fun moveRssSources(sources: Array<out RssSource>, top: Boolean) {
    appDb.changeRules("moveRss", sources, top)
}

internal fun moveReplaceRules(rules: List<ReplaceRule>, top: Boolean, mode: OrderMode) {
    appDb.changeRules("moveReplacements", rules, top, mode.ordinal)
    ContentRules.invalidate()
}

internal fun enableReplaceRules(rows: List<ReplaceRule>, enabled: Boolean) {
    appDb.changeRules("enableReplacements", rows, enabled)
    ContentRules.invalidate()
}

internal fun reorderReplaceRules(changes: Map<ReplaceRule, Int>, renumber: Boolean = false) {
    appDb.changeRules("orderReplacements", changes.map { (row, target) -> arrayOf<Any?>(row.id, row.order, target) }, renumber)
    ContentRules.invalidate()
}

internal fun enableRssSources(rows: List<RssSource>, enabled: Boolean) {
    appDb.changeRules("enableRss", rows, enabled)
}

internal fun reorderRssSources(changes: Map<RssSource, Int>, renumber: Boolean = false) {
    appDb.changeRules("orderRss", changes.keys, changes.values, renumber)
}
