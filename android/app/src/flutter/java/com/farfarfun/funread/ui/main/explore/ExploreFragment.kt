package com.farfarfun.funread.ui.main.explore

import android.os.Bundle
import android.view.View
import androidx.fragment.app.viewModels
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderTab
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.source.clearExploreKindsCache
import com.farfarfun.funread.help.source.exploreKinds
import com.farfarfun.funread.ui.book.explore.ExploreShowActivity
import com.farfarfun.funread.ui.book.search.SearchActivity
import com.farfarfun.funread.ui.book.search.SearchScope
import com.farfarfun.funread.ui.book.source.edit.BookSourceEditActivity
import com.farfarfun.funread.ui.login.SourceLoginActivity
import com.farfarfun.funread.utils.startActivity
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class ExploreFragment() : ReaderTab("explore") {
    constructor(position: Int) : this() {
        requireArguments().putInt("position", position)
    }

    private val model by viewModels<ExploreViewModel>()
    private val query = MutableStateFlow("")
    private var sources = emptyMap<String, BookSourcePart>()
    override val labels = mapOf(
        "title" to R.string.screen_find, "empty" to R.string.explore_empty,
        "group" to R.string.group, "edit" to R.string.edit, "top" to R.string.to_top,
        "login" to R.string.login, "search" to R.string.search, "refresh" to R.string.refresh,
        "prompt" to R.string.draw, "confirm" to R.string.sure_del,
        "yes" to R.string.yes, "no" to R.string.no
    )

    override fun settings() = mapOf("eInk" to AppConfig.isEInkMode)

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        viewLifecycleOwner.lifecycleScope.launch {
            viewLifecycleOwner.repeatOnLifecycle(Lifecycle.State.RESUMED) {
                val dao = appDb.bookSourceDao
                query.collectLatest { key ->
                    val rows = when {
                        key.isBlank() -> dao.flowExplore()
                        key.startsWith("group:") -> dao.flowGroupExplore(key.substringAfter("group:"))
                        else -> dao.flowExplore(key)
                    }
                    rows.combine(dao.flowExploreGroups()) { list, groups -> list to groups }
                        .conflate().catch { AppLog.put("发现界面更新数据出错", it) }
                        .collect { (list, groups) ->
                            sources = list.associateBy { it.bookSourceUrl }
                            val items = list.map {
                                mapOf("key" to it.bookSourceUrl, "name" to it.bookSourceName,
                                    "login" to it.hasLoginUrl, "updated" to it.lastUpdateTime)
                            }
                            channel.invokeMethod("update", mapOf("items" to items, "groups" to groups))
                            delay(500)
                        }
                }
            }
        }
    }

    override fun onPause() {
        channel.invokeMethod("blur", null)
        super.onPause()
    }

    fun compressExplore() = channel.invokeMethod("compress", null)

    override suspend fun handle(call: MethodCall): Any? {
        if (call.method == "query") {
            query.value = call.arguments as String
            return null
        }
        val key = if (call.method == "open") call.argument<String>("key") else call.arguments as String
        val source = sources[key] ?: return null
        when (call.method) {
            "edit" -> startActivity<BookSourceEditActivity> { putExtra("sourceUrl", key) }
            "top" -> model.topSource(source)
            "search" -> startActivity<SearchActivity> {
                putExtra("searchScope", SearchScope(source).toString())
            }
            "login" -> if (source.hasLoginUrl) startActivity<SourceLoginActivity> {
                putExtra("type", "bookSource")
                putExtra("key", key)
            }
            "refresh" -> source.clearExploreKindsCache()
            "delete" -> model.deleteSource(source)
            "kinds" -> return withContext(IO) {
                source.exploreKinds().map { kind ->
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
                if (!url.isNullOrBlank()) startActivity<ExploreShowActivity> {
                    putExtra("sourceUrl", key)
                    putExtra("exploreName", call.argument<String>("title"))
                    putExtra("exploreUrl", url)
                }
            }
            else -> error("Unknown discovery action")
        }
        return null
    }
}
