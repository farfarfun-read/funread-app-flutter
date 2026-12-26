package com.farfarfun.funread.ui.rss.source.manage

import android.app.Application
import com.farfarfun.funread.api.GroupList
import com.farfarfun.funread.api.deleteRssSelection
import com.farfarfun.funread.api.editRssSourceGroups
import com.farfarfun.funread.api.enableRssSources
import com.farfarfun.funread.api.exportRssSources
import com.farfarfun.funread.api.moveRssSources
import com.farfarfun.funread.api.reorderRssSources
import com.farfarfun.funread.base.SourceManageViewModel
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.help.DefaultData
import com.farfarfun.funread.utils.stackTraceStr
import com.farfarfun.funread.utils.toastOnUi
import java.io.File

class RssSourceViewModel(application: Application) : SourceManageViewModel(application, GroupList.Rss) {
    fun topSource(vararg sources: RssSource) = write { moveRssSources(sources, true) }
    fun bottomSource(vararg sources: RssSource) = write { moveRssSources(sources, false) }
    fun del(vararg sources: RssSource) = write { deleteRssSelection(sources.asList()) }

    fun upOrder(moved: Map<RssSource, Int> = emptyMap()) = write { reorderRssSources(moved, renumber = true) }
    fun enable(rows: List<RssSource>, enabled: Boolean) = write { enableRssSources(rows, enabled) }
    fun reorder(changes: Map<RssSource, Int>) = write { reorderRssSources(changes) }

    fun saveToFile(sources: List<RssSource>, success: (file: File) -> Unit) {
        executeLazy(context = writes) { exportRssSources(context.filesDir, sources) }
            .onSuccess { success(it) }.onError { context.toastOnUi(it.stackTraceStr) }.start()
    }

    fun selectionAddToGroups(sources: List<RssSource>, groups: String) =
        write { editRssSourceGroups(sources, add = groups) }

    fun selectionRemoveFromGroups(sources: List<RssSource>, groups: String) =
        write { editRssSourceGroups(sources, remove = groups) }

    fun importDefault() = write { DefaultData.importDefaultRssSources() }
}
