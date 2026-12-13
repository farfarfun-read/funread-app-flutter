package com.farfarfun.funread.ui.book.searchContent

import android.content.Intent
import android.text.style.CharacterStyle
import android.text.style.ForegroundColorSpan
import android.text.style.UnderlineSpan
import androidx.activity.viewModels
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderFlutterActivity
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.IntentData
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.lib.theme.accentColor
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.utils.eventObservable
import com.farfarfun.funread.utils.getCompatColor
import com.farfarfun.funread.utils.hexString
import com.farfarfun.funread.utils.postEvent
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class SearchContentActivity : ReaderFlutterActivity("searchContent") {
    private val model by viewModels<SearchContentViewModel>()
    private var search: Job? = null
    private var revision = 0
    private val results get() = model.searchResultList

    override val labels = mapOf(
        "search" to R.string.search, "replace" to R.string.replace,
        "count" to R.string.search_content_size, "empty" to R.string.search_content_empty,
        "top" to R.string.go_to_top, "bottom" to R.string.go_to_bottom
    )

    override fun settings() = mapOf("bar" to bottomBackground)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        eventObservable<Pair<Book, BookChapter>>(EventBus.SAVE_CONTENT).observe(this) { (book, chapter) ->
            if (model.bookUrl == book.bookUrl) model.cacheChapterNames.add(chapter.getFileName())
        }
    }

    private suspend fun prepare(): Map<String, Any> {
        val url = checkNotNull(intent.getStringExtra("bookUrl"))
        val files = withContext(IO) {
            model.prepareBook(url)
            model.book?.let { BookHelp.getChapterFiles(it) }
        }
        files?.let { model.cacheChapterNames.addAll(it) }
        val previous = IntentData.get<List<SearchResult>>("searchResultList")
        if (previous != null) {
            results.clear()
            results.addAll(previous)
        }
        val word = intent.getStringExtra("searchWord").orEmpty()
        return mapOf(
            "query" to word, "fresh" to (previous == null && results.isEmpty()),
            "position" to intent.getIntExtra("searchResultIndex", 0),
            "replace" to model.replaceEnabled, "size" to results.size, "revision" to revision
        )
    }

    private fun publish(running: Boolean, empty: Boolean = false) {
        channel.invokeMethod("progress", mapOf(
            "size" to results.size, "revision" to revision, "running" to running, "empty" to empty
        ))
    }

    private fun start(query: String) {
        if (query.isBlank()) return
        search?.cancel()
        val current = ++revision
        results.clear()
        model.lastQuery = query
        model.searchResultCounts = 0
        publish(true)
        search = lifecycleScope.launch {
            try {
                val chapters = withContext(IO) { appDb.bookChapterDao.getChapterList(model.bookUrl) }
                for (chapter in chapters) {
                    ensureActive()
                    if (model.book?.isLocal != true && chapter.getFileName() !in model.cacheChapterNames) continue
                    val hits = withContext(IO) { model.searchChapter(query, chapter) }
                    if (hits.isNotEmpty()) {
                        results.addAll(hits)
                        publish(true)
                    }
                }
                publish(false, results.isEmpty())
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                AppLog.put("全文搜索出错\n${e.localizedMessage}", e)
                if (current == revision) publish(false)
            }
        }
    }

    private fun render(result: SearchResult): Map<String, Any> {
        val normal = getCompatColor(R.color.primaryText).hexString.substring(2)
        val text = result.getHtmlCompat(normal, accentColor.hexString.substring(2))
        val runs = arrayListOf<List<Any?>>()
        var from = 0
        while (from < text.length) {
            val to = text.nextSpanTransition(from, text.length, CharacterStyle::class.java)
            val color = text.getSpans(from, to, ForegroundColorSpan::class.java).lastOrNull()?.foregroundColor
            val underline = text.getSpans(from, to, UnderlineSpan::class.java).isNotEmpty()
            runs.add(listOf(text.subSequence(from, to).toString(), color, underline))
            from = to
        }
        return mapOf("runs" to runs, "current" to (model.book?.durChapterIndex == result.chapterIndex))
    }

    override suspend fun handle(call: MethodCall): Any? {
        when (call.method) {
            "ready" -> return prepare()
            "search" -> start((call.arguments as String).trim())
            "replace" -> model.replaceEnabled = call.arguments as Boolean
            "stop" -> {
                search?.cancel()
                publish(false)
            }
            "row", "open" -> {
                if (call.argument<Int>("revision") != revision) return null
                val index = checkNotNull(call.argument<Int>("index"))
                val hit = results.getOrNull(index) ?: return null
                if (call.method == "row") return render(hit)
                search?.cancel()
                val list = results.toList()
                postEvent(EventBus.SEARCH_RESULT, list)
                val key = System.currentTimeMillis()
                IntentData.put("searchResult$key", hit)
                IntentData.put("searchResultList$key", list)
                setResult(RESULT_OK, Intent().putExtra("key", key).putExtra("index", index))
                finish()
            }
            else -> error("Unknown text search action")
        }
        return null
    }
}
