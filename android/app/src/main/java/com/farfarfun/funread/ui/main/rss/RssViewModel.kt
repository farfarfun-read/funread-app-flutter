package com.farfarfun.funread.ui.main.rss

import com.farfarfun.funread.help.source.sourceScriptEnd
import android.app.Application
import com.farfarfun.funread.api.moveRssSources
import com.script.rhino.runScriptWithContext
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.help.source.SourceHelp
import com.farfarfun.funread.utils.toastOnUi

class RssViewModel(application: Application) : BaseViewModel(application) {

    fun topSource(vararg sources: RssSource) = move(sources, true)
    fun bottomSource(vararg sources: RssSource) = move(sources, false)

    private fun move(sources: Array<out RssSource>, top: Boolean) {
        execute {
            moveRssSources(sources, top)
        }
    }

    fun del(vararg rssSource: RssSource) {
        execute {
            SourceHelp.deleteRssSources(rssSource.toList())
        }
    }

    fun disable(rssSource: RssSource) {
        execute {
            rssSource.enabled = false
            appDb.rssSourceDao.update(rssSource)
        }
    }

    fun getSingleUrl(rssSource: RssSource, onSuccess: (url: String) -> Unit) {
        execute {
            var sortUrl = rssSource.sortUrl
            if (!sortUrl.isNullOrBlank()) {
                val end = sortUrl.sourceScriptEnd()
                if (end >= 0) {
                    val jsStr = sortUrl.substring(4, end)
                    val result = runScriptWithContext {
                        rssSource.evalJS(jsStr)?.toString()
                    }
                    if (!result.isNullOrBlank()) {
                        sortUrl = result
                    }
                }
                if (sortUrl.contains("::")) {
                    return@execute sortUrl.split("::")[1]
                } else {
                    return@execute sortUrl
                }
            }
            rssSource.sourceUrl
        }.timeout(10000)
            .onSuccess {
                onSuccess.invoke(it)
            }.onError {
                context.toastOnUi(it.localizedMessage)
            }
    }


}
