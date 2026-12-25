package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb

internal enum class SourceFilter {
    All, Enabled, Disabled, Login, Ungrouped, ExploreOn, ExploreOff, Group, Text
}

internal fun enabledSourceRows(query: String?) = with(appDb.bookSourceDao) {
    if (query.isNullOrEmpty()) flowEnabled() else flowSearchEnabled(query)
}

internal fun enabledSourceGroups() = appDb.bookSourceDao.flowEnabledGroups()

internal fun sourceGroups(list: GroupList) = when (list) {
    GroupList.Books -> appDb.bookSourceDao.flowGroups()
    GroupList.Rss -> appDb.rssSourceDao.flowGroups()
    GroupList.Replace -> appDb.replaceRuleDao.flowGroups()
}

internal fun bookSourceRows(query: String, shortcut: Int) = with(appDb.bookSourceDao) {
    when (sourceFilter(GroupList.Books, shortcut, query)) {
        SourceFilter.All -> flowAll()
        SourceFilter.Enabled -> flowEnabled()
        SourceFilter.Disabled -> flowDisabled()
        SourceFilter.Login -> flowLogin()
        SourceFilter.Ungrouped -> flowNoGroup()
        SourceFilter.ExploreOn -> flowEnabledExplore()
        SourceFilter.ExploreOff -> flowDisabledExplore()
        SourceFilter.Group -> flowGroupSearch(query.substringAfter(':'))
        SourceFilter.Text -> flowSearch(query)
    }
}

internal fun rssSourceRows(query: String, shortcut: Int) = with(appDb.rssSourceDao) {
    when (sourceFilter(GroupList.Rss, shortcut, query)) {
        SourceFilter.All -> flowAll()
        SourceFilter.Enabled -> flowEnabled()
        SourceFilter.Disabled -> flowDisabled()
        SourceFilter.Login -> flowLogin()
        SourceFilter.Ungrouped -> flowNoGroup()
        SourceFilter.Group -> flowGroupSearch(query.substringAfter(':'))
        SourceFilter.Text -> flowSearch(query)
        else -> error("Invalid RSS filter")
    }
}

internal fun replaceRuleRows(query: String, shortcut: Int) = with(appDb.replaceRuleDao) {
    when (sourceFilter(GroupList.Replace, shortcut, query)) {
        SourceFilter.All -> flowAll()
        SourceFilter.Ungrouped -> flowNoGroup()
        SourceFilter.Group -> flowGroupSearch("%${query.substringAfter(':')}%")
        SourceFilter.Text -> flowSearch("%$query%")
        else -> error("Invalid replacement filter")
    }
}
