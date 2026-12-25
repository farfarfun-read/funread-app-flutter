package com.farfarfun.funread.api

import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.webBook.WebBook
import com.farfarfun.funread.utils.mapParallelSafe
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.asFlow
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.mapNotNull
import kotlinx.coroutines.withTimeout

internal class CoverCandidates(private val name: String, credit: String) {
    private val author = AppPattern.stripCredit(credit, author = true)
    private val defaultCover = SearchBook(originName = "默认封面", name = name, author = author,
        coverUrl = "use_default_cover")

    fun load(refresh: Boolean) = flow {
        val dao = appDb.searchBookDao
        if (!refresh) {
            val cached = dao.getEnableHasCover(name, author)
            emit(listOf(defaultCover) + cached)
            if (cached.size > 1) return@flow
        }
        emit(listOf(defaultCover))
        val candidates = linkedMapOf<String, SearchBook>()
        val limit = AppConfig.threadCount.coerceIn(1, AppConst.MAX_THREAD)
        appDb.bookSourceDao.allEnabledPart.asFlow().mapNotNull { it.getBookSource() }
            .mapParallelSafe(limit) { source ->
                if (source.ruleSearch?.coverUrl.isNullOrBlank()) return@mapParallelSafe null
                withTimeout(60000L) {
                    val first = WebBook.searchBookAwait(source, name, shouldBreak = { it > 0 }).firstOrNull()
                    first?.takeIf { matchesCover(name, author, it) }
                }
            }.collect { book ->
                if (book == null || book.bookUrl in candidates) return@collect
                currentCoroutineContext().ensureActive()
                if (editedBookSource(book.origin)?.enabled != true) return@collect
                dao.insert(book)
                candidates[book.bookUrl] = book
                emit(listOf(defaultCover) + candidates.values.sortedBy { it.originOrder })
            }
    }.conflate().flowOn(IO)
}
