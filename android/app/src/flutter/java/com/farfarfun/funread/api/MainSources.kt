package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.help.source.SourceHelp
import com.farfarfun.funread.help.source.clearExploreKindsCache
import com.farfarfun.funread.help.source.exploreKinds
import com.farfarfun.funread.help.source.sourceScriptEnd
import com.farfarfun.funread.model.NativeCore
import com.script.rhino.runScriptWithContext
import kotlinx.coroutines.flow.combine

private fun mainFilter(discovery: Boolean, key: String) =
    SourceFilter.entries[NativeCore.mainSourceFilter(discovery, key.toCharArray())]

internal fun discoveryRows(key: String) = with(appDb.bookSourceDao) {
    val rows = when (mainFilter(true, key)) {
        SourceFilter.All -> flowExplore()
        SourceFilter.Group -> flowGroupExplore(key.substringAfter(':'))
        SourceFilter.Text -> flowExplore(key)
        else -> error("Invalid discovery filter")
    }
    rows.combine(flowExploreGroups()) { list, groups -> list to groups }
}

internal fun subscriptionRows(key: String) = with(appDb.rssSourceDao) {
    val rows = when (mainFilter(false, key)) {
        SourceFilter.All -> flowEnabled()
        SourceFilter.Group -> flowEnabledByGroup(key.substringAfter(':'))
        SourceFilter.Text -> flowEnabled(key)
        else -> error("Invalid subscription filter")
    }
    rows.combine(flowEnabledGroups()) { list, groups -> list to groups }
}

internal fun pinDiscovery(source: BookSourcePart) {
    val dao = appDb.bookSourceDao
    appDb.runInTransaction {
        val order = edgeOrders(intArrayOf(source.customOrder), dao.minOrder, true, OrderMode.Source)
        dao.upOrder(source.bookSourceUrl, order.single())
    }
}

internal fun deleteDiscovery(source: BookSourcePart) = SourceHelp.deleteBookSourceParts(listOf(source))

internal fun deleteSubscription(source: RssSource) = SourceHelp.deleteRssSources(listOf(source))

internal suspend fun discoveryKinds(key: String) = editedBookSource(key)
    ?.takeIf { it.enabledExplore }?.exploreKinds().orEmpty()

internal suspend fun discoveryTarget(key: String, title: String?, url: String?) =
    discoveryKinds(key).firstOrNull {
        it.title == title && it.url == url && !it.url.isNullOrBlank() && !it.title.startsWith("ERROR:")
    }

internal suspend fun refreshDiscovery(key: String) {
    editedBookSource(key)?.clearExploreKindsCache()
}

internal data class FeedTarget(val url: String, val internalReader: Boolean)

internal suspend fun singleFeed(source: RssSource): FeedTarget {
    val rule = source.sortUrl?.takeUnless { it.isBlank() }
    var value = rule ?: source.sourceUrl
    if (rule != null) {
        val end = rule.sourceScriptEnd()
        if (end >= 0) {
            val script = rule.substring(4, end)
            val result = runScriptWithContext { source.evalJS(script)?.toString() }
            if (!result.isNullOrBlank()) value = result
        }
    }
    val range = checkNotNull(NativeCore.rssTarget(value.toCharArray(), rule != null))
    return FeedTarget(value.substring(range[0], range[1]), range[2] == 1)
}
