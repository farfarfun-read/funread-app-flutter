package com.farfarfun.funread.ui.book.explore

import androidx.activity.viewModels
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderFlutterActivity
import com.farfarfun.funread.ui.book.info.BookInfoActivity
import com.farfarfun.funread.ui.book.search.bookResult
import com.farfarfun.funread.ui.main.bookshelf.ShelfPane
import com.farfarfun.funread.utils.startActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall

class ExploreShowActivity : ReaderFlutterActivity("exploreBooks") {
    private val model by viewModels<ExploreShowViewModel>()
    override val labels = mapOf(
        "empty" to R.string.empty, "end" to R.string.bottom_line, "error" to R.string.error
    )

    override fun settings() = mapOf(
        "title" to intent.getStringExtra("exploreName").orEmpty(),
        "failure" to getString(R.string.error_load_msg, "点击查看详情")
    )

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.platformViewsController.registry.registerViewFactory("funread/cover", ShelfPane.Covers())
    }

    override suspend fun handle(call: MethodCall): Any? {
        when (call.method) {
            "ready" -> {
                model.booksData.observe(this) { books ->
                    channel.invokeMethod("books", books.map { bookResult(it, model.isInBookShelf(it)) })
                }
                model.errorLiveData.observe(this) { channel.invokeMethod("error", it) }
                model.upAdapterLiveData.observe(this) {
                    val keys = model.booksData.value.orEmpty().filter(model::isInBookShelf).map { it.bookUrl }
                    channel.invokeMethod("shelf", keys)
                }
                model.initData(intent)
            }
            "more" -> model.explore()
            "open" -> {
                val book = model.booksData.value?.firstOrNull { it.bookUrl == call.arguments } ?: return null
                startActivity<BookInfoActivity> {
                    putExtra("name", book.name)
                    putExtra("author", book.author)
                    putExtra("bookUrl", book.bookUrl)
                }
            }
            else -> error("Unknown discovery list action")
        }
        return null
    }
}
