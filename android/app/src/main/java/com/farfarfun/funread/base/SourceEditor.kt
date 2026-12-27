package com.farfarfun.funread.base

import com.farfarfun.funread.api.DraftFields
import com.farfarfun.funread.ui.widget.text.EditEntity
import android.content.Context
import com.farfarfun.funread.R

interface SourceEditor {
    val rssEditor: Boolean
    fun selectEditorTab(index: Int)
    val hasLogin: Boolean
    val autoComplete: Boolean
    fun runEditorAction(id: Int)
}

internal fun Context.sourceTabs(rss: Boolean) = if (rss) {
    listOf(getString(R.string.source_tab_base), getString(R.string.source_tab_list), "WEB_VIEW")
} else {
    listOf(R.string.source_tab_base, R.string.source_tab_search, R.string.source_tab_find,
        R.string.source_tab_info, R.string.source_tab_toc, R.string.source_tab_content).map { getString(it) }
}

internal fun List<EditEntity>.draftFields() = DraftFields(associate { it.key to it.value })
