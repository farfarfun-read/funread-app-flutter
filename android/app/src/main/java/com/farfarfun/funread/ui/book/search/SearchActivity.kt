package com.farfarfun.funread.ui.book.search

import android.content.Context
import android.content.Intent
import androidx.activity.viewModels
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.api.enabledSourceGroups
import com.farfarfun.funread.api.hasLocalTitle
import com.farfarfun.funread.api.searchSuggestions
import com.farfarfun.funread.base.ReaderFlutterActivity
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.data.entities.BaseBook
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.data.entities.SearchKeyword
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.ui.about.AppLogDialog
import com.farfarfun.funread.ui.book.info.BookInfoActivity
import com.farfarfun.funread.ui.book.source.manage.BookSourceActivity
import com.farfarfun.funread.base.coverSettings
import com.farfarfun.funread.base.resultCover
import com.farfarfun.funread.utils.getPrefBoolean
import com.farfarfun.funread.utils.putPrefBoolean
import com.farfarfun.funread.utils.startActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class SearchActivity : ReaderFlutterActivity("search"), SearchScopeDialog.Callback {
    companion object {
        fun start(context: Context, key: String?) {
            context.startActivity<SearchActivity> { putExtra("key", key) }
        }
    }

    private val model by viewModels<SearchViewModel>()
    private data class Query(val key: String, val request: Int, val submitted: Boolean = false)
    private val query = MutableStateFlow(Query("", 0))
    private var local = emptyList<Book>()
    private var history = emptyList<SearchKeyword>()
    private var results = emptyList<SearchBook>()
    private var ready = false
    private var pendingKeyboard = false
    private val precise get() = getPrefBoolean(PreferKey.precisionSearch)
    private val scope get() = model.searchScope

    override val labels = mapOf(
        "hint" to R.string.search_book_key, "shelf" to R.string.bookshelf,
        "history" to R.string.searchHistory, "clear" to R.string.clear,
        "precision" to R.string.precision_search, "sources" to R.string.book_source_manage,
        "scope" to R.string.groups_or_source, "log" to R.string.log,
        "all" to R.string.all_source, "prompt" to R.string.draw,
        "confirm" to R.string.sure_clear_search_history, "yes" to R.string.yes,
        "no" to R.string.no, "search" to R.string.search
    )

    override fun settings() = mapOf("key" to intent.getStringExtra("key").orEmpty(), "precision" to precise)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        intent.getStringExtra("searchScope")?.let { scope.update(it, false) }
        model.isSearchLiveData.observe(this) { sendStatus() }
        model.upAdapterLiveData.observe(this) { sendResults() }
        model.searchBookLiveData.observe(this) {
            if (!query.value.submitted) return@observe
            results = it
            sendResults()
        }
        model.searchFinishLiveData.observe(this) {
            if (it && ready && query.value.submitted && !scope.isAll()) {
                channel.invokeMethod("empty", mapOf(
                    "request" to query.value.request, "scope" to scope.display, "precision" to precise
                ))
            }
        }
        lifecycleScope.launch {
            query.collectLatest { current ->
                searchSuggestions(current.key)
                    .catch { AppLog.put("搜索界面获取搜索历史数据失败", it) }
                    .collect { (list, keys) ->
                        if (query.value !== current) return@collect
                        local = list
                        history = keys
                        if (ready) channel.invokeMethod("suggest", suggestions())
                    }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        (supportFragmentManager.findFragmentByTag("scope") as? SearchScopeDialog)?.dismissAllowingStateLoss()
        if (ready) begin(Query("", -1)) else model.stop()
        intent.getStringExtra("searchScope")?.let { scope.update(it, false) }
        if (ready) channel.invokeMethod("intent", intent.getStringExtra("key").orEmpty())
    }

    override fun onResume() {
        super.onResume()
        model.resume()
    }

    override fun onPause() {
        pendingKeyboard = false
        model.pause()
        super.onPause()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus && pendingKeyboard) showKeyboard()
    }

    private fun showKeyboard() {
        pendingKeyboard = !hasWindowFocus()
        if (!pendingKeyboard) {
            WindowCompat.getInsetsController(window, currentFocus ?: window.decorView)
                .show(WindowInsetsCompat.Type.ime())
        }
    }

    private fun suggestions() = mapOf(
        "request" to query.value.request,
        "books" to local.map { mapOf("name" to it.name, "key" to it.bookUrl) },
        "history" to history.map { it.word }
    )

    private fun sendStatus() {
        if (ready && query.value.submitted) channel.invokeMethod("status", mapOf(
            "request" to query.value.request,
            "loading" to (model.isSearchLiveData.value == true),
            "more" to model.hasMore
        ))
    }

    private fun sendResults() {
        // A stopped list can still receive updated shelf markers when returning from details.
        if (!ready || (!query.value.submitted && results.isEmpty())) return
        channel.invokeMethod("results", mapOf("request" to query.value.request, "items" to results.map {
            bookResult(it, model.isInBookShelf(it), it.origins.size)
        }))
    }

    private fun begin(next: Query, keepResults: Boolean = false) {
        local = emptyList()
        history = emptyList()
        if (!keepResults) results = emptyList()
        query.value = next
        if (next.submitted) {
            model.saveSearchKey(next.key)
            model.search(next.key)
        } else {
            model.stop()
        }
    }

    private fun scopeChanged() {
        model.stop()
        results = emptyList()
        if (ready) channel.invokeMethod("scopeChanged", mapOf("request" to query.value.request))
    }

    override fun onSearchScopeOk(searchScope: SearchScope) {
        scope.update(searchScope.toString())
        scopeChanged()
    }

    override suspend fun handle(call: MethodCall): Any? {
        val key = call.arguments as? String ?: ""
        when (call.method) {
            "artwork" -> return coverSettings(80)
            "preview" -> return resultCover(call, results, 80, wifiOnly = true)
            "keyboard" -> showKeyboard()
            "ready" -> {
                ready = true
                return suggestions() + ("key" to intent.getStringExtra("key").orEmpty())
            }
            "query", "submit", "stop" -> {
                val request = call.argument<Int>("request") ?: return null
                val term = call.argument<String>("key").orEmpty().trim()
                val submit = call.method == "submit" && term.isNotEmpty()
                begin(Query(term, request, submit), keepResults = call.method == "stop")
            }
            "next" -> if (query.value.submitted && call.arguments == query.value.request) model.search("")
            "clear" -> model.clearHistory()
            "delete" -> history.firstOrNull { it.word == key }?.let { model.deleteHistory(it) }
            "hasLocal" -> return withContext(IO) { hasLocalTitle(key) }
            "precision" -> putPrefBoolean(PreferKey.precisionSearch, call.arguments as Boolean)
            "menu" -> {
                val before = scope.selection
                val current = query.value
                val groups = enabledSourceGroups().first()
                if (current !== query.value || before !== scope.selection) return null
                if (!scope.isSource() && !scope.isAll() && scope.displayNames.none { it in groups }) {
                    scope.update("")
                    scopeChanged()
                }
                return mapOf("selected" to scope.displayNames, "groups" to groups, "source" to scope.isSource())
            }
            "add", "remove" -> {
                if (call.method == "add") scope.update(key) else scope.remove(key)
                scopeChanged()
            }
            "sources" -> startActivity<BookSourceActivity>()
            "scope" -> SearchScopeDialog().show(supportFragmentManager, "scope")
            "log" -> AppLogDialog().show(supportFragmentManager, "logs")
            "local", "open" -> {
                val book: BaseBook? = if (call.method == "local") local.firstOrNull { it.bookUrl == key }
                    else results.firstOrNull { it.bookUrl == key }
                if (book != null) startActivity<BookInfoActivity> {
                    putExtra("name", book.name)
                    putExtra("author", book.author)
                    putExtra("bookUrl", key)
                }
            }
            else -> error("Unknown search action")
        }
        return null
    }
}


internal fun Context.bookResult(book: SearchBook, inShelf: Boolean, count: Int? = null) =
    mapOf(
        "key" to book.bookUrl, "name" to book.name, "author" to book.author,
        "by" to getString(R.string.author_show, book.author),
        "latest" to book.latestChapterTitle?.takeIf(String::isNotEmpty)?.let { title ->
            getString(R.string.lasted_show, title)
        },
        "intro" to book.trimIntro(this), "kinds" to book.getKindList(),
        "inShelf" to inShelf, "count" to count,
        "cover" to book.coverUrl, "origin" to book.origin, "wifi" to AppConfig.loadCoverOnlyWifi
    )
