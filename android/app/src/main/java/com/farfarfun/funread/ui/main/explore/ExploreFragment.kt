package com.farfarfun.funread.ui.main.explore

import com.farfarfun.funread.R
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.ui.main.SourceTab
import com.farfarfun.funread.api.discoveryKinds
import com.farfarfun.funread.api.discoveryTarget
import com.farfarfun.funread.api.refreshDiscovery
import com.farfarfun.funread.api.pinDiscovery
import com.farfarfun.funread.api.deleteDiscovery
import com.farfarfun.funread.ui.book.explore.ExploreShowActivity
import com.farfarfun.funread.ui.book.search.SearchActivity
import com.farfarfun.funread.ui.book.search.SearchScope
import com.farfarfun.funread.ui.book.source.edit.BookSourceEditActivity
import com.farfarfun.funread.ui.login.SourceLoginActivity
import com.farfarfun.funread.utils.startActivity
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.withContext

class ExploreFragment : SourceTab("book_sources") {
    override val labels = mapOf(
        "title" to R.string.screen_find, "empty" to R.string.explore_empty,
        "group" to R.string.group, "edit" to R.string.edit, "top" to R.string.to_top,
        "login" to R.string.login, "search" to R.string.search, "refresh" to R.string.refresh,
        "prompt" to R.string.draw, "confirm" to R.string.sure_del,
        "yes" to R.string.yes, "no" to R.string.no
    )

    fun compressExplore() = channel.invokeMethod("compress", null)

    override suspend fun handle(call: MethodCall): Any? {
        val source = selected(call) { appDb.bookSourceDao.getBookSourcePart(it) }
            ?.takeIf { it.enabledExplore && it.hasExploreUrl } ?: return null
        val key = source.bookSourceUrl
        when (call.method) {
            "edit" -> startActivity<BookSourceEditActivity> { putExtra("sourceUrl", key) }
            "top" -> withContext(IO) { pinDiscovery(source) }
            "search" -> startActivity<SearchActivity> {
                putExtra("searchScope", SearchScope(source).toString())
            }
            "login" -> if (source.hasLoginUrl) startActivity<SourceLoginActivity> {
                putExtra("type", "bookSource")
                putExtra("key", key)
            }
            "refresh" -> withContext(IO) { refreshDiscovery(source.bookSourceUrl) }
            "delete" -> withContext(IO) { deleteDiscovery(source) }
            "kinds" -> return withContext(IO) {
                discoveryKinds(source.bookSourceUrl).map { kind ->
                    val style = kind.style()
                    mapOf(
                        "title" to kind.title, "url" to kind.url,
                        "grow" to style.layout_flexGrow.toDouble(),
                        "shrink" to style.layout_flexShrink.toDouble(),
                        "basis" to style.layout_flexBasisPercent.toDouble(),
                        "wrap" to style.layout_wrapBefore
                    )
                }
            }
            "open" -> {
                val url = call.argument<String>("url")
                val title = call.argument<String>("title")
                val kind = withContext(IO) {
                    discoveryTarget(source.bookSourceUrl, title, url)
                } ?: return null
                if (isResumed && current(call)) startActivity<ExploreShowActivity> {
                    putExtra("sourceUrl", key)
                    putExtra("exploreName", kind.title)
                    putExtra("exploreUrl", kind.url)
                }
            }
            else -> error("Unknown discovery action")
        }
        return null
    }
}
