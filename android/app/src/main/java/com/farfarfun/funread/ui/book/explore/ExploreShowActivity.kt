package com.farfarfun.funread.ui.book.explore

import androidx.activity.viewModels
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderFlutterActivity
import com.farfarfun.funread.ui.book.info.BookInfoActivity
import com.farfarfun.funread.ui.book.search.bookResult
import com.farfarfun.funread.base.coverSettings
import com.farfarfun.funread.base.resultCover
import com.farfarfun.funread.utils.startActivity
import io.flutter.plugin.common.MethodCall

class ExploreShowActivity : ReaderFlutterActivity("exploreBooks") {
    private val model by viewModels<ExploreShowViewModel>()
    private var observing = false
    private var request = 0L
    private val books get() = model.page.value?.books.orEmpty()

    override val labels = mapOf(
        "empty" to R.string.empty, "end" to R.string.bottom_line, "error" to R.string.error
    )

    override fun settings() = mapOf(
        "title" to intent.getStringExtra("exploreName").orEmpty(),
        "failure" to getString(R.string.error_load_msg, "点击查看详情")
    )


    private fun observePages() {
        if (observing) return
        observing = true
        model.page.observe(this) { page ->
            if (page == null || page.request != request) return@observe
            if (page.error != null) {
                channel.invokeMethod("error", mapOf("request" to request, "message" to page.error))
            } else {
                channel.invokeMethod("books", mapOf(
                    "request" to request, "items" to page.books.map { bookResult(it, model.isInBookShelf(it)) }
                ))
            }
        }
        model.upAdapterLiveData.observe(this) {
            val keys = books.filter(model::isInBookShelf).map { it.bookUrl }
            channel.invokeMethod("shelf", mapOf("request" to request, "keys" to keys))
        }
    }

    override suspend fun handle(call: MethodCall): Any? {
        when (call.method) {
            "artwork" -> return coverSettings(80)
            "preview" -> return resultCover(call, books, 80, wifiOnly = true)
            "ready", "more" -> {
                request = (call.arguments as Number).toLong()
                if (call.method == "ready") {
                    model.initData(intent, request)
                    observePages()
                } else model.explore(request)
            }
            "open" -> {
                val book = books.firstOrNull { it.bookUrl == call.arguments } ?: return null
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
