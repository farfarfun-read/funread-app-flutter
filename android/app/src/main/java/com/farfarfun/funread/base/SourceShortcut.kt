package com.farfarfun.funread.base

import android.content.Context
import com.farfarfun.funread.R

private val filters = intArrayOf(
    R.string.enabled, R.string.disabled, R.string.need_login, R.string.no_group,
    R.string.enabled_explore, R.string.disabled_explore
)

internal fun Context.sourceShortcut(query: String?): Int =
    if (query.isNullOrEmpty()) 0 else filters.indexOfFirst { getString(it) == query } + 1
