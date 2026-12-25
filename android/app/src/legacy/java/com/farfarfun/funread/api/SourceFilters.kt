package com.farfarfun.funread.api

internal fun sourceFilter(list: GroupList, shortcut: Int, query: String) = when {
    query.isEmpty() || (list == GroupList.Rss && query.isBlank()) -> SourceFilter.All
    shortcut == 4 -> SourceFilter.Ungrouped
    shortcut in 1..3 && list != GroupList.Replace -> SourceFilter.entries[shortcut]
    shortcut in 5..6 && list == GroupList.Books -> SourceFilter.entries[shortcut]
    query.startsWith("group:") -> SourceFilter.Group
    else -> SourceFilter.Text
}
