package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.help.source.clearExploreKindsCache
import com.farfarfun.funread.help.source.exploreKinds
import com.farfarfun.funread.help.source.sourceScriptEnd
import com.farfarfun.funread.model.NativeCore
import com.script.rhino.runScriptWithContext

internal fun pinDiscovery(source: BookSourcePart) {
    appDb.changeRules("pinDiscovery", source.bookSourceUrl)
}

internal fun deleteDiscovery(source: BookSourcePart) = deleteBookSelection(listOf(source))

internal fun deleteSubscription(source: RssSource) = deleteRssSelection(listOf(source))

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
