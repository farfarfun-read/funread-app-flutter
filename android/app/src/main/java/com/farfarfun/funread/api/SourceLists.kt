package com.farfarfun.funread.api

import com.farfarfun.funread.constant.SourceType
import com.farfarfun.funread.data.dao.Row
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.data.entities.SortableBookSource
import com.farfarfun.funread.utils.NetworkUtils
import kotlinx.coroutines.flow.map

internal fun enabledSourceGroups() = appDb.observe("book_sources") { appDb.sourceGroups("enabled") }

internal fun sourceGroups(list: GroupList) = appDb.observe(list.table) { appDb.sourceGroups(list.table) }

internal fun rssSourceRows(query: String, shortcut: Int) = appDb.observe("rssSources") {
    appDb.sources("rssSources", query, shortcut, Row::readRssSource)
}

internal fun replaceRuleRows(query: String, shortcut: Int) = appDb.observe("replace_rules") {
    appDb.sources("replace_rules", query, shortcut, Row::readReplaceRule)
}

internal class SourceRows(val sources: List<BookSourcePart>, val hosts: Map<String, String>)

internal fun sortedBookSourceRows(
    query: String, shortcut: Int, sort: BookSourceSort, ascending: Boolean, byDomain: Boolean
) = appDb.observe("book_sources") {
    appDb.sources("book_sources", query, shortcut, Row::readBookSourcePart)
}.map { rows ->
    if (!byDomain) return@map SourceRows(rows.sourceOrder(sort, ascending), emptyMap())
    val hosts = rows.associate { it.bookSourceUrl to (NetworkUtils.getSubDomainOrNull(it.bookSourceUrl) ?: "#") }
    SourceRows(rows.sourceOrder(sort, ascending, hosts::getValue), hosts)
}

// Lightweight source rows compare equal by URL even after an editor has replaced the source.
internal fun BookSourcePart.sameSourceEntry(other: SortableBookSource) =
    bookSourceUrl == other.bookSourceUrl && bookSourceName == other.bookSourceName &&
        lastUpdateTime == other.lastUpdateTime

internal fun deleteBookSelection(rows: List<BookSourcePart>) =
    SourceRegistry.remove(rows.map { it.bookSourceUrl }, SourceType.book) { appDb.changeRules("checkSources", true, rows) }

internal fun deleteRssSelection(rows: List<RssSource>) =
    SourceRegistry.remove(rows.map { it.sourceUrl }, SourceType.rss) { appDb.changeRules("checkSources", false, rows) }

internal fun enableBookSources(rows: List<BookSourcePart>, enabled: Boolean, explore: Boolean = false) {
    appDb.changeRules(if (explore) "enableExplore" else "enableBooks", rows, enabled)
}
