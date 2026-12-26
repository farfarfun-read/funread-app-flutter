package com.farfarfun.funread.api

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.R
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.Debug
import com.farfarfun.funread.model.webBook.SearchModel
import com.farfarfun.funread.ui.book.search.SearchScope
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.isJson
import com.farfarfun.funread.utils.printOnDebug
import com.farfarfun.funread.web.socket.socketCommand
import com.farfarfun.funread.web.webDebugFrame
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

private const val SEARCH_FINISH = "Search finish"
private const val DEBUG_FINISH = "调试结束"

/** A close reason, when present, is sent after the text of the same reply. */
internal suspend fun webSocketRequest(
    endpoint: String,
    payload: String,
    reply: (text: String?, closeReason: String?) -> Unit
) {
    val search = endpoint == "searchBook"
    val rss = endpoint == "rssSourceDebug"
    val finish = if (search) SEARCH_FINISH else DEBUG_FINISH
    try {
        val command = if (payload.isJson()) socketCommand(payload) else null
        if (command == null) return reply("数据必须为Json格式", finish)
        val tag = command.tag
        val key = command.key
        if ((!search && tag.isNullOrBlank()) || (!rss && key.isNullOrBlank())) {
            return reply(appCtx.getString(R.string.cannot_empty), finish)
        }
        if (search) {
            // The search model and every database write belong to this request's job.
            coroutineScope {
                val events = object : SearchModel.CallBack {
                    override fun getSearchScope() = SearchScope(AppConfig.searchScope)
                    override fun onSearchStart() = Unit
                    override fun onSearchSuccess(searchBooks: List<SearchBook>) =
                        reply(GSON.toJson(searchBooks), null)
                    override fun onSearchFinish(isEmpty: Boolean, hasMore: Boolean) = reply(null, finish)
                    override fun onSearchCancel(exception: Throwable?) = reply(null, exception?.toString() ?: finish)
                }
                SearchModel(this, events).search(System.currentTimeMillis(), checkNotNull(key))
            }
            return
        }
        val output = Debug.Callback { state, text ->
            when (webDebugFrame(state)) {
                1 -> reply(text, null)
                2 -> reply(text, finish)
                else -> Unit
            }
        }
        if (rss) {
            val source = editedRssSource(checkNotNull(tag))
                ?: return reply(appCtx.getString(R.string.error_no_source), finish)
            debugFeed(source, output)
        } else {
            val source = editedBookSource(checkNotNull(tag))
                ?: return reply(appCtx.getString(R.string.error_no_source), finish)
            debugBook(source, checkNotNull(key), output)
        }
    } catch (error: Exception) {
        currentCoroutineContext().ensureActive()
        error.printOnDebug()
        if (search) reply(null, error.toString())
        else reply(appCtx.getString(R.string.error_no_source), finish)
    }
}
