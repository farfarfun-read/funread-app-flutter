package com.farfarfun.funread.api

import com.farfarfun.funread.model.NativeCore

internal fun sourceFilter(list: GroupList, shortcut: Int, query: String) =
    SourceFilter.entries[NativeCore.sourceFilter(list.ordinal, shortcut, query.toCharArray())]
