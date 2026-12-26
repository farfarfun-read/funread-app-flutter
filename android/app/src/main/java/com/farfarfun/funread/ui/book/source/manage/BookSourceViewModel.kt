package com.farfarfun.funread.ui.book.source.manage

import android.app.Application
import com.farfarfun.funread.api.BookSourceSort
import com.farfarfun.funread.api.GroupList
import com.farfarfun.funread.api.deleteBookSelection
import com.farfarfun.funread.api.editBookSourceGroups
import com.farfarfun.funread.api.enableBookSources
import com.farfarfun.funread.api.exportBookSources
import com.farfarfun.funread.api.moveBookSelection
import com.farfarfun.funread.api.reorderBookSources
import com.farfarfun.funread.api.selectedSources
import com.farfarfun.funread.base.SourceManageViewModel
import com.farfarfun.funread.base.sourceShortcut
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.utils.stackTraceStr
import com.farfarfun.funread.utils.toastOnUi
import java.io.File

class BookSourceViewModel(application: Application) : SourceManageViewModel(application, GroupList.Books) {
    fun topSource(vararg sources: BookSourcePart) = write { moveBookSelection(sources.asList(), true) }
    fun bottomSource(vararg sources: BookSourcePart) = write { moveBookSelection(sources.asList(), false) }
    fun del(sources: List<BookSourcePart>) = write { deleteBookSelection(sources) }

    fun reorder(changes: Map<BookSourcePart, Int>) = write { reorderBookSources(changes) }

    // The legacy adapter mutates the displayed objects before ending the drag.
    fun upOrder(items: List<BookSourcePart>) {
        val changes = items.associate { it.copy() to it.customOrder }
        write { reorderBookSources(changes, checkOrder = false) }
    }

    fun enable(enable: Boolean, items: List<BookSourcePart>) = write { enableBookSources(items, enable) }
    fun enableExplore(enable: Boolean, items: List<BookSourcePart>) =
        write { enableBookSources(items, enable, explore = true) }

    fun selectionAddToGroups(sources: List<BookSourcePart>, groups: String) =
        write { editBookSourceGroups(sources, add = groups) }

    fun selectionRemoveFromGroups(sources: List<BookSourcePart>, groups: String) =
        write { editBookSourceGroups(sources, remove = groups) }

    fun saveToFile(
        selection: List<BookSourcePart>,
        itemCount: Int,
        searchKey: String?,
        sortAscending: Boolean,
        sort: BookSourceSort,
        success: (file: File) -> Unit
    ) {
        executeLazy(context = writes) {
            val sources = selectedSources(selection, itemCount, searchKey.orEmpty(),
                context.sourceShortcut(searchKey), sortAscending, sort)
            exportBookSources(context.filesDir, sources)
        }.onSuccess { success(it) }.onError { context.toastOnUi(it.stackTraceStr) }.start()
    }
}
