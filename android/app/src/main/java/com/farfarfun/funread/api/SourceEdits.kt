package com.farfarfun.funread.api

import com.farfarfun.funread.R
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BaseSource
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.help.AppCacheManager
import com.farfarfun.funread.help.config.SourceConfig
import com.farfarfun.funread.help.source.clearExploreKindsCache
import com.farfarfun.funread.help.source.removeSortCache
import com.farfarfun.funread.model.SharedJsScope
import kotlinx.coroutines.CancellationException
import splitties.init.appCtx

internal fun editorSourceGroups() = appDb.bookSourceDao.allGroups()
internal fun editedBookSource(key: String) = appDb.bookSourceDao.getBookSource(key)
internal fun editedRssSource(key: String) = appDb.rssSourceDao.getByKey(key)

internal fun BookSource.matchesEditor(other: BookSource) =
    equal(other) && exploreScreen.orEmpty() == other.exploreScreen.orEmpty()

internal fun RssSource.matchesEditor(other: RssSource) =
    equal(other) && jsLib.orEmpty() == other.jsLib.orEmpty() && ruleImage.orEmpty() == other.ruleImage.orEmpty() &&
        contentWhitelist.orEmpty() == other.contentWhitelist.orEmpty() &&
        contentBlacklist.orEmpty() == other.contentBlacklist.orEmpty() &&
        shouldOverrideUrlLoading.orEmpty() == other.shouldOverrideUrlLoading.orEmpty()

private fun BaseSource.requireIdentity() {
    require(getKey().isNotBlank() && getTag().isNotBlank()) { appCtx.getString(R.string.non_null_name_url) }
}

private suspend fun invalidateSourceCache(block: suspend () -> Unit) {
    try {
        block()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        // The database has already committed. A retry could overwrite a later edit.
        AppLog.put("清除源缓存失败", e)
    }
}

internal suspend fun saveBookSourceEdit(original: BookSource?, draft: BookSource): BookSource {
    draft.requireIdentity()
    val key = draft.bookSourceUrl
    val same = original?.bookSourceUrl == key
    appDb.runInTransaction {
        val current = original?.let { editedBookSource(it.bookSourceUrl) }
        checkWrite(original != null, current != null, same, !same && editedBookSource(key) != null)
        if (original != null) {
            check(current != null && current.matchesEditor(original) && current.lastUpdateTime == original.lastUpdateTime) {
                "书源已变更，请重新打开"
            }
            draft.respondTime = current.respondTime
            draft.weight = current.weight
            draft.ruleReview = current.ruleReview
            if (!same) {
                appDb.bookSourceDao.delete(current)
                appDb.cacheDao.deleteSourceVariables(current.bookSourceUrl)
            }
        }
        if (current == null || !draft.matchesEditor(current)) draft.lastUpdateTime = System.currentTimeMillis()
        appDb.bookSourceDao.insert(draft)
    }
    if (original != null) invalidateSourceCache {
        if (!same) AppCacheManager.clearSourceVariables()
        SourceConfig.removeSource(original.bookSourceUrl)
        if (original.jsLib != draft.jsLib) SharedJsScope.remove(original.jsLib)
        if (original.exploreUrl != draft.exploreUrl) original.clearExploreKindsCache()
    }
    return draft
}

internal suspend fun saveRssSourceEdit(original: RssSource?, draft: RssSource): RssSource {
    draft.requireIdentity()
    val key = draft.sourceUrl
    val same = original?.sourceUrl == key
    appDb.runInTransaction {
        val current = original?.let { editedRssSource(it.sourceUrl) }
        checkWrite(original != null, current != null, same, !same && editedRssSource(key) != null)
        if (original != null) {
            check(current != null && current.matchesEditor(original) && current.lastUpdateTime == original.lastUpdateTime) {
                "订阅源已变更，请重新打开"
            }
            draft.customOrder = current.customOrder
            if (!same) {
                appDb.rssSourceDao.delete(current)
                appDb.rssStarDao.updateOrigin(key, current.sourceUrl)
                appDb.rssArticleDao.updateOrigin(key, current.sourceUrl)
                appDb.cacheDao.deleteSourceVariables(current.sourceUrl)
            }
        }
        if (current == null || !draft.matchesEditor(current)) draft.lastUpdateTime = System.currentTimeMillis()
        appDb.rssSourceDao.insert(draft)
    }
    if (original != null) invalidateSourceCache {
        if (!same) AppCacheManager.clearSourceVariables()
        if (original.jsLib != draft.jsLib) SharedJsScope.remove(original.jsLib)
        if (original.sortUrl != draft.sortUrl) original.removeSortCache()
    }
    return draft
}
