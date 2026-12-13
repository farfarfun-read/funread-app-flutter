package com.farfarfun.funread.help.source

import com.farfarfun.funread.constant.SourceType
import com.farfarfun.funread.data.entities.BaseSource
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.model.SharedJsScope
import org.mozilla.javascript.Scriptable
import kotlin.coroutines.CoroutineContext

fun BaseSource.getShareScope(coroutineContext: CoroutineContext? = null): Scriptable? {
    return SharedJsScope.getScope(jsLib, coroutineContext)
}

fun BaseSource.getSourceType(): Int {
    return when (this) {
        is BookSource -> SourceType.book
        is RssSource -> SourceType.rss
        else -> error("unknown source type: ${this::class.simpleName}.")
    }
}
