package com.farfarfun.funread.ui.rss.source.manage

import android.app.Application
import com.farfarfun.funread.api.moveRssSources
import com.farfarfun.funread.api.GroupList
import com.farfarfun.funread.api.changeGroup
import com.farfarfun.funread.api.editSourceGroups
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.help.DefaultData
import com.farfarfun.funread.help.source.SourceHelp
import com.farfarfun.funread.utils.FileUtils
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.stackTraceStr
import com.farfarfun.funread.utils.toastOnUi
import java.io.File

/**
 * 订阅源管理数据修改
 * 修改数据要copy,直接修改会导致界面不刷新
 */
class RssSourceViewModel(application: Application) : BaseViewModel(application) {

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

    fun update(vararg rssSource: RssSource) {
        execute { appDb.rssSourceDao.update(*rssSource) }
    }

    fun upOrder(moved: Map<RssSource, Int> = emptyMap()) {
        execute {
            val sources = appDb.rssSourceDao.all
            for ((index: Int, source: RssSource) in sources.withIndex()) {
                source.customOrder = moved[source] ?: (index + 1)
            }
            appDb.rssSourceDao.update(*sources.toTypedArray())
        }
    }

    fun enableSelection(sources: List<RssSource>) {
        execute {
            val array = Array(sources.size) {
                sources[it].copy(enabled = true)
            }
            appDb.rssSourceDao.update(*array)
        }
    }

    fun disableSelection(sources: List<RssSource>) {
        execute {
            val array = Array(sources.size) {
                sources[it].copy(enabled = false)
            }
            appDb.rssSourceDao.update(*array)
        }
    }

    fun saveToFile(sources: List<RssSource>, success: (file: File) -> Unit) {
        execute {
            val path = "${context.filesDir}/shareRssSource.json"
            FileUtils.delete(path)
            val file = FileUtils.createFileWithReplace(path)
            file.writeText(GSON.toJson(sources))
            file
        }.onSuccess {
            success.invoke(it)
        }.onError {
            context.toastOnUi(it.stackTraceStr)
        }
    }

    fun selectionAddToGroups(sources: List<RssSource>, groups: String) {
        execute { editSourceGroups(sources.map { it.sourceUrl }, rss = true, add = groups) }
    }

    fun selectionRemoveFromGroups(sources: List<RssSource>, groups: String) {
        execute { editSourceGroups(sources.map { it.sourceUrl }, rss = true, remove = groups) }
    }

    fun addGroup(group: String) {
        execute { changeGroup(GroupList.Rss, null, group) }
    }

    fun upGroup(oldGroup: String, newGroup: String?) {
        execute { changeGroup(GroupList.Rss, oldGroup, newGroup) }
    }

    fun delGroup(group: String) = upGroup(group, null)

    fun importDefault() {
        execute {
            DefaultData.importDefaultRssSources()
        }
    }

    fun disable(rssSource: RssSource) {
        execute {
            rssSource.enabled = false
            appDb.rssSourceDao.update(rssSource)
        }
    }

}
