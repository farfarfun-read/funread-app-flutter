package com.farfarfun.funread.ui.book.source.manage

import android.app.Application
import com.farfarfun.funread.api.moveBookSources
import com.farfarfun.funread.api.GroupList
import com.farfarfun.funread.api.changeGroup
import com.farfarfun.funread.api.editSourceGroups
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.help.source.SourceHelp
import com.farfarfun.funread.utils.stackTraceStr
import com.farfarfun.funread.utils.toastOnUi
import com.farfarfun.funread.api.BookSourceSort
import com.farfarfun.funread.api.selectedSources
import com.farfarfun.funread.api.exportBookSources
import com.farfarfun.funread.base.sourceShortcut
import java.io.File

/**
 * 书源管理数据修改
 * 修改数据要copy,直接修改会导致界面不刷新
 */
class BookSourceViewModel(application: Application) : BaseViewModel(application) {

    fun topSource(vararg sources: BookSourcePart) = move(sources, true)
    fun bottomSource(vararg sources: BookSourcePart) = move(sources, false)

    private fun move(sources: Array<out BookSourcePart>, top: Boolean) {
        execute {
            moveBookSources(sources.map { it.bookSourceUrl }, IntArray(sources.size) { sources[it].customOrder }, top)
        }
    }

    fun del(sources: List<BookSourcePart>) {
        execute {
            SourceHelp.deleteBookSourceParts(sources)
        }
    }

    fun upOrder(items: List<BookSourcePart>) {
        if (items.isEmpty()) return
        execute {
            appDb.bookSourceDao.upOrder(items)
        }
    }

    fun enable(enable: Boolean, items: List<BookSourcePart>) {
        execute {
            appDb.bookSourceDao.enable(enable, items)
        }
    }

    fun enableExplore(enable: Boolean, items: List<BookSourcePart>) {
        execute {
            appDb.bookSourceDao.enableExplore(enable, items)
        }
    }

    fun selectionAddToGroups(sources: List<BookSourcePart>, groups: String) {
        execute { editSourceGroups(sources.map { it.bookSourceUrl }, rss = false, add = groups) }
    }

    fun selectionRemoveFromGroups(sources: List<BookSourcePart>, groups: String) {
        execute { editSourceGroups(sources.map { it.bookSourceUrl }, rss = false, remove = groups) }
    }

    fun saveToFile(
        selection: List<BookSourcePart>,
        itemCount: Int,
        searchKey: String?,
        sortAscending: Boolean,
        sort: BookSourceSort,
        success: (file: File) -> Unit
    ) {
        execute {
            val sources = selectedSources(selection, itemCount, searchKey.orEmpty(),
                context.sourceShortcut(searchKey), sortAscending, sort)
            exportBookSources(context.filesDir, sources)
        }.onSuccess {
            success(it)
        }.onError {
            context.toastOnUi(it.stackTraceStr)
        }
    }

    fun addGroup(group: String) {
        execute { changeGroup(GroupList.Books, null, group) }
    }

    fun upGroup(oldGroup: String, newGroup: String?) {
        execute { changeGroup(GroupList.Books, oldGroup, newGroup) }
    }

    fun delGroup(group: String) = upGroup(group, null)

}
