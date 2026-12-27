package com.farfarfun.funread.ui.rss.article

import android.os.Bundle
import androidx.fragment.app.activityViewModels
import androidx.fragment.app.viewModels
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderTab
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.base.readerImage
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.RssArticle
import com.farfarfun.funread.ui.rss.read.ReadRssActivity
import com.farfarfun.funread.utils.getCompatColor
import com.farfarfun.funread.utils.startActivity
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.withContext
import kotlinx.coroutines.launch

class RssArticlesFragment() : ReaderTab() {
    constructor(sortName: String, sortUrl: String) : this() {
        arguments = Bundle().apply {
            putString("sortName", sortName)
            putString("sortUrl", sortUrl)
        }
    }

    private val host by activityViewModels<RssSortViewModel>()
    private val model by viewModels<RssArticlesViewModel>()
    private var ready = false
    private var initial = true

    override val labels = mapOf("end" to R.string.bottom_line, "error" to R.string.error)

    override fun settings() = buildMap<String, Any> {
        put("style", host.rssSource?.articleStyle ?: 0)
        put("read", requireContext().getCompatColor(R.color.tv_text_summary))
        if (host.isGridLayout) put("placeholder", requireContext().drawableBytes(R.drawable.image_rss_article))
        put("failed", getString(R.string.error_load_msg, "点击查看详情"))
    }

    private suspend fun query() = mapOf("store" to withContext(IO) { appDb.readHandle() },
        "origin" to host.rssSource?.sourceUrl.orEmpty(), "sort" to model.sortName)

    private fun state() = checkNotNull(model.state.value).let {
        mapOf("loading" to it.loading, "more" to it.more, "error" to it.error)
    }

    private fun publish() {
        if (ready) channel.invokeMethod("state", state())
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        model.init(arguments, host.feed)
        model.state.observe(this) { publish() }
        host.feed?.let { feed ->
            lifecycleScope.launch {
                appDb.changes("rssArticles", "rssReadRecords", emitInitialState = false).collect {
                    if (ready && host.feed === feed) channel.invokeMethod("rows", query())
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        if (initial) {
            initial = false
            refresh()
        }
    }

    override fun onDestroy() {
        ready = false
        super.onDestroy()
    }

    private fun refresh() {
        host.feed?.let { model.load(it, refresh = true) }
    }

    override suspend fun handle(call: MethodCall): Any? {
        when (call.method) {
            "ready" -> {
                val query = query()
                ready = true
                return state() + query
            }
            "refresh" -> refresh()
            "more" -> {
                if (!model.isLoading && (model.state.value?.more == true || call.arguments == true)) {
                    host.feed?.let { model.load(it, refresh = false) }
                } else publish()
            }
            "read", "image" -> {
                val origin = call.argument<String>("origin") ?: return null
                val link = call.argument<String>("link") ?: return null
                if (origin != host.rssSource?.sourceUrl) return null
                if (call.method == "image") {
                    val row = withContext(IO) { appDb.rssArticleDao.get(origin, link) } ?: return null
                    if (row.sort != model.sortName || row.image != call.argument<String>("image")) return null
                    return requireContext().readerImage(origin, row.image,
                        call.argument<Int>("width")!!, call.argument<Int>("height")!!)
                }
                val item = RssArticle(origin = origin, link = link, sort = model.sortName,
                    title = call.argument<String>("title") ?: return null)
                host.read(item) {
                    if (isResumed) startActivity<ReadRssActivity> {
                        putExtra("title", item.title)
                        putExtra("origin", item.origin)
                        putExtra("link", item.link)
                    }
                }
            }
            else -> error("Unknown RSS article action")
        }
        return null
    }
}
