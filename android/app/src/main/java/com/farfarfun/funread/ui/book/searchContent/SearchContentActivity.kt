package com.farfarfun.funread.ui.book.searchContent

import android.content.Intent
import androidx.activity.viewModels
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderFlutterActivity
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.IntentData
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.utils.eventObservable
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall

class SearchContentActivity : ReaderFlutterActivity("searchContent") {
    private val model by viewModels<SearchContentViewModel>()
    private var selected = false

    override val labels = mapOf(
        "search" to R.string.search, "replace" to R.string.replace,
        "count" to R.string.search_content_size, "empty" to R.string.search_content_empty,
        "top" to R.string.go_to_top, "bottom" to R.string.go_to_bottom
    )

    override fun settings() = mapOf("bar" to bottomBackground, "ink" to AppConfig.isEInkMode)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        eventObservable<Pair<Book, BookChapter>>(EventBus.SAVE_CONTENT).observe(this) { (book, chapter) ->
            model.downloaded(book, chapter)
        }
        model.progress.observe(this) { channel.invokeMethod("progress", it) }
    }

    override suspend fun handle(call: MethodCall): Any? {
        when (call.method) {
            "ready" -> return model.prepare(
                checkNotNull(intent.getStringExtra("bookUrl")), intent.getStringExtra("searchWord").orEmpty(),
                IntentData.get(intent.getStringExtra("resultKey")), intent.getIntExtra("searchResultIndex", 0)
            )
            "search" -> model.start((call.arguments as String).trim())
            "replace" -> model.replace = call.arguments as Boolean
            "stop" -> model.stop()
            "row" -> return model.row(call.argument<Int>("revision"), checkNotNull(call.argument<Int>("index")))
            "open" -> {
                val index = checkNotNull(call.argument<Int>("index"))
                val list = model.select(call.argument<Int>("revision"), index) ?: return null
                if (selected) return null
                selected = true
                val key = IntentData.put("searchResult${System.nanoTime()}", list)
                setResult(RESULT_OK, Intent().putExtra("key", key).putExtra("index", index))
                finish()
            }
            else -> error("Unknown text search action")
        }
        return null
    }
}
