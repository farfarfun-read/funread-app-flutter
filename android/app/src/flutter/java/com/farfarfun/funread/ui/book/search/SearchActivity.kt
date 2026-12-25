package com.farfarfun.funread.ui.book.search

import android.content.Context
import android.content.Intent
import androidx.activity.viewModels
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderFlutterActivity
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.data.appDb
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
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class SearchActivity : ReaderFlutterActivity("search"), SearchScopeDialog.Callback {
    companion object {
        fun start(context: Context, key: String?) {
            context.startActivity<SearchActivity> { putExtra("key", key) }
        }
    }

    private val model by viewModels<SearchViewModel>()
    private val query = MutableStateFlow("")
    private var groups = emptyList<String>()
    private var local = emptyList<Book>()
    private var history = emptyList<SearchKeyword>()
    private var results = emptyList<SearchBook>()
    private var stopped = false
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
        scope.stateLiveData.observe(this) { if (ready) channel.invokeMethod("scopeChanged", null) }
        model.isSearchLiveData.observe(this) { sendStatus() }
        model.upAdapterLiveData.observe(this) { sendResults() }
        model.searchBookLiveData.observe(this) {
            results = it
            sendResults()
        }
        model.searchFinishLiveData.observe(this) {
            if (it && !scope.isAll()) {
                channel.invokeMethod("empty", mapOf("scope" to scope.display, "precision" to precise))
            }
        }
        lifecycleScope.launch {
            appDb.bookSourceDao.flowEnabledGroups().collect { groups = it }
        }
        lifecycleScope.launch {
            query.collectLatest { key ->
                val books = if (key.isBlank()) flowOf(emptyList()) else appDb.bookDao.flowSearch(key)
                val words = if (key.isBlank()) appDb.searchKeywordDao.flowByTime()
                    else appDb.searchKeywordDao.flowSearch(key)
                books.combine(words) { list, keys -> list to keys }
                    .catch { AppLog.put("搜索界面获取搜索历史数据失败", it) }
                    .collect { (list, keys) ->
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
        intent.getStringExtra("searchScope")?.let { scope.update(it, false) }
        channel.invokeMethod("intent", intent.getStringExtra("key").orEmpty())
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
        "books" to local.map { mapOf("name" to it.name, "key" to it.bookUrl) },
        "history" to history.map { it.word }
    )

    private fun sendStatus() {
        if (ready) channel.invokeMethod("status", mapOf(
            "loading" to (model.isSearchLiveData.value == true),
            "more" to (!stopped && model.hasMore && model.searchKey.isNotEmpty())
        ))
    }

    private fun sendResults() {
        if (!ready) return
        channel.invokeMethod("results", results.map {
            bookResult(it, model.isInBookShelf(it), it.origins.size)
        })
    }

    private fun submit(key: String) {
        if (key.isBlank()) return
        stopped = false
        model.saveSearchKey(key)
        model.searchKey = ""
        model.search(key)
    }

    override fun onSearchScopeOk(searchScope: SearchScope) {
        scope.update(searchScope.toString())
    }

    override suspend fun handle(call: MethodCall): Any? {
        val key = call.arguments as? String ?: ""
        when (call.method) {
            "artwork" -> return coverSettings(80)
            "preview" -> return resultCover(call, results, 80, wifiOnly = true)
            "keyboard" -> showKeyboard()
            "ready" -> {
                ready = true
                return suggestions()
            }
            "query" -> {
                model.stop()
                query.value = key.trim()
            }
            "submit" -> submit(key.trim())
            "next" -> if (!stopped && model.isSearchLiveData.value == false && model.hasMore) model.search("")
            "stop" -> {
                stopped = true
                model.stop()
                sendStatus()
            }
            "clear" -> model.clearHistory()
            "delete" -> history.firstOrNull { it.word == key }?.let { model.deleteHistory(it) }
            "hasLocal" -> return withContext(IO) { appDb.bookDao.findByName(key).isNotEmpty() }
            "precision" -> putPrefBoolean(PreferKey.precisionSearch, call.arguments as Boolean)
            "menu" -> {
                if (!scope.isSource() && scope.displayNames.none { it in groups } && !scope.isAll()) {
                    scope.update("")
                }
                return mapOf("selected" to scope.displayNames, "groups" to groups, "source" to scope.isSource())
            }
            "add" -> scope.update(key)
            "remove" -> scope.remove(key)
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
