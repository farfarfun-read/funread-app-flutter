package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.help.DefaultData
import com.farfarfun.funread.help.config.LocalConfig

// Only advance a built-in rule version after the replacement transaction commits.
internal enum class DefaultRules(private val key: String, private val version: Int) {
    Speech("httpTtsVersion", 6),
    Toc("txtTocRuleVersion", 3),
    Rss("rssSourceVersion", 7),
    Dictionary("needUpDictRule", 2);

    fun install() {
        appDb.runInTransaction {
            when (this) {
                Speech -> {
                    val rows = DefaultData.httpTTS
                    check(rows.isNotEmpty())
                    appDb.httpTTSDao.deleteDefault()
                    appDb.httpTTSDao.insert(*rows.toTypedArray())
                }
                Toc -> {
                    val rows = DefaultData.txtTocRules
                    check(rows.isNotEmpty())
                    appDb.txtTocRuleDao.deleteDefault()
                    appDb.txtTocRuleDao.insert(*rows.toTypedArray())
                }
                Rss -> {
                    val rows = DefaultData.rssSources
                    check(rows.isNotEmpty())
                    appDb.rssSourceDao.deleteDefault()
                    appDb.rssSourceDao.insert(*rows.toTypedArray())
                }
                Dictionary -> appDb.dictRuleDao.insert(*DefaultData.dictRules.toTypedArray())
            }
        }
    }

    fun upgrade() {
        if (LocalConfig.getInt(key, 0) >= version) return
        install()
        check(LocalConfig.edit().putInt(key, version).commit())
    }
}
