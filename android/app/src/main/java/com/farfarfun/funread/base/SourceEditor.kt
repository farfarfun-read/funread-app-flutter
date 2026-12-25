package com.farfarfun.funread.base

import android.content.Context
import android.view.Menu
import com.farfarfun.funread.R

interface SourceEditor {
    val rssEditor: Boolean
    fun selectEditorTab(index: Int)
    fun prepareEditorMenu(menu: Menu)
}

internal fun Context.sourceTabs(rss: Boolean) = if (rss) {
    listOf(getString(R.string.source_tab_base), getString(R.string.source_tab_list), "WEB_VIEW")
} else {
    listOf(R.string.source_tab_base, R.string.source_tab_search, R.string.source_tab_find,
        R.string.source_tab_info, R.string.source_tab_toc, R.string.source_tab_content).map { getString(it) }
}

internal data class SourceOptions(val enabled: Boolean, val explore: Boolean, val cookies: Boolean, val type: Int = 0)
