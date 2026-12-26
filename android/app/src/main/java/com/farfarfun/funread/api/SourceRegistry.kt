package com.farfarfun.funread.api

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.constant.SourceType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BaseSource
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.help.AppCacheManager
import com.farfarfun.funread.help.config.SourceConfig
import com.farfarfun.funread.model.AudioPlay
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.model.ReadManga
import com.farfarfun.funread.utils.EncoderUtils
import com.farfarfun.funread.utils.NetworkUtils
import com.farfarfun.funread.utils.splitNotBlank
import com.farfarfun.funread.utils.toastOnUi

internal object SourceRegistry {

    private val list18Plus by lazy {
        try {
            return@lazy String(appCtx.assets.open("18PlusList.txt").use { it.readBytes() })
                .splitNotBlank("\n").map {
                    EncoderUtils.base64Decode(it)
                }.toHashSet()
        } catch (_: Exception) {
            return@lazy emptySet()
        }
    }

    fun getSource(key: String?): BaseSource? {
        key ?: return null
        if (ReadBook.bookSource?.bookSourceUrl == key) {
            return ReadBook.bookSource
        } else if (AudioPlay.bookSource?.bookSourceUrl == key) {
            return AudioPlay.bookSource
        } else if (ReadManga.bookSource?.bookSourceUrl == key) {
            return ReadManga.bookSource
        }
        return editedBookSource(key)
            ?: editedRssSource(key)
    }

    fun getSource(key: String?, @SourceType.Type type: Int): BaseSource? {
        key ?: return null
        return when (type) {
            SourceType.book -> editedBookSource(key)
            SourceType.rss -> editedRssSource(key)
            else -> null
        }
    }

    fun change(key: String, @SourceType.Type type: Int, delete: Boolean, verify: () -> Unit) {
        if (delete) {
            remove(listOf(key), type, verify)
        } else {
            appDb.runInTransaction {
                verify()
                when (type) {
                    SourceType.book -> appDb.bookSourceDao.enable(key, false)
                    SourceType.rss -> appDb.rssSourceDao.enable(key, false)
                    else -> error("无效的来源类型")
                }
            }
        }
    }

    // Validate the entire selection before deletion. Preferences cannot take part in a SQLite rollback.
    fun remove(keys: List<String>, @SourceType.Type type: Int, verify: () -> Unit = {}) {
        if (keys.isEmpty()) return
        val urls = keys.distinct()
        require(urls.none { it.isBlank() })
        appDb.runInTransaction {
            verify()
            for (key in urls) {
                when (type) {
                    SourceType.book -> appDb.bookSourceDao.delete(key)
                    SourceType.rss -> {
                        appDb.rssSourceDao.delete(key)
                        appDb.rssArticleDao.delete(key)
                    }
                    else -> error("无效的来源类型")
                }
                appDb.cacheDao.deleteSourceVariables(key)
            }
        }
        if (type == SourceType.book) urls.forEach(SourceConfig::removeSource)
        AppCacheManager.clearSourceVariables()
    }

    fun insertRssSource(rssSources: List<RssSource>) {
        val rssSourcesGroup = rssSources.groupBy {
            is18Plus(it.sourceUrl)
        }
        rssSourcesGroup[true]?.forEach {
            appCtx.toastOnUi("${it.sourceName}是18+网址,禁止导入.")
        }
        rssSourcesGroup[false]?.let {
            appDb.rssSourceDao.insert(*it.toTypedArray())
        }
    }

    fun insertBookSource(bookSources: List<BookSource>) {
        val bookSourcesGroup = bookSources.groupBy {
            is18Plus(it.bookSourceUrl)
        }
        bookSourcesGroup[true]?.forEach {
            appCtx.toastOnUi("${it.bookSourceName}是18+网址,禁止导入.")
        }
        bookSourcesGroup[false]?.let {
            appDb.bookSourceDao.insert(*it.toTypedArray())
        }
        adjustSortNumber()
    }

    private fun is18Plus(url: String?): Boolean {
        if (list18Plus.isEmpty()) {
            return false
        }
        url ?: return false
        val baseUrl = NetworkUtils.getBaseUrl(url) ?: return false
        kotlin.runCatching {
            val host = baseUrl.split("//", ".").let {
                if (it.size > 2) "${it[it.lastIndex - 1]}.${it.last()}" else return false
            }
            return list18Plus.contains(host)
        }
        return false
    }

    fun adjustSortNumber() {
        val dao = appDb.bookSourceDao
        appDb.runInTransaction {
            if (dao.maxOrder > 99999 || dao.minOrder < -99999 || dao.hasDuplicateOrder) {
                dao.allPart.forEachIndexed { index, row ->
                    if (row.customOrder != index) {
                        dao.upOrder(row.bookSourceUrl, index)
                        appDb.searchBookDao.upOrder(row.bookSourceUrl, index)
                    }
                }
            }
        }
    }
}
