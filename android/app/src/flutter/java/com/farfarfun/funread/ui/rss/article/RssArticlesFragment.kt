package com.farfarfun.funread.ui.rss.article

import android.os.Bundle
import android.view.View
import androidx.fragment.app.activityViewModels
import androidx.fragment.app.viewModels
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.base.readerImage
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.RssArticle
import com.farfarfun.funread.ui.rss.read.ReadRssActivity
import com.farfarfun.funread.utils.getCompatColor
import com.farfarfun.funread.utils.startActivity
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.launch

class RssArticlesFragment() : ReaderPane("articles") {
    constructor(sortName: String, sortUrl: String) : this() {
        requireArguments().apply {
            putString("sortName", sortName)
            putString("sortUrl", sortUrl)
        }
    }

    private val host by activityViewModels<RssSortViewModel>()
    private val model by viewModels<RssArticlesViewModel>()
    private var items = emptyList<RssArticle>()
    private var ready = false
    private var initial = true
    private var more = true
    private var errorMessage: String? = null

    override fun shouldAttachEngineToActivity() = false
    override val labels = mapOf("end" to R.string.bottom_line, "error" to R.string.error)

    override fun settings() = buildMap<String, Any> {
        put("style", host.rssSource?.articleStyle ?: 0)
        put("read", requireContext().getCompatColor(R.color.tv_text_summary))
        if (host.isGridLayout) put("placeholder", requireContext().drawableBytes(R.drawable.image_rss_article))
        put("failed", getString(R.string.error_load_msg, "点击查看详情"))
    }

    private fun rows() = items.map {
        mapOf("link" to it.link, "title" to it.title, "date" to it.pubDate.orEmpty(),
            "image" to it.image?.takeIf(String::isNotBlank), "read" to it.read)
    }

    private fun state() = mapOf("loading" to (more && model.isLoading), "more" to more, "error" to errorMessage)

    private fun publish() {
        if (ready) channel.invokeMethod("state", state())
    }

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        model.init(arguments)
        model.loadFinallyLiveData.observe(viewLifecycleOwner) {
            more = it
            publish()
        }
        model.loadErrorLiveData.observe(viewLifecycleOwner) {
            errorMessage = it
            publish()
        }
        host.url?.let { origin ->
            viewLifecycleOwner.lifecycleScope.launch {
                appDb.rssArticleDao.flowByOriginSort(origin, model.sortName).catch {
                    AppLog.put("订阅文章界面获取数据失败\n${it.localizedMessage}", it)
                }.flowOn(IO).collect {
                    items = it
                    if (ready) channel.invokeMethod("rows", rows())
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

    override fun onDestroyView() {
        ready = false
        super.onDestroyView()
    }

    private fun refresh() {
        host.rssSource?.let {
            errorMessage = null
            more = true
            model.loadArticles(it)
            publish()
        }
    }

    override suspend fun handle(call: MethodCall): Any? {
        when (call.method) {
            "ready" -> {
                ready = true
                return state() + ("rows" to rows())
            }
            "refresh" -> refresh()
            "more" -> {
                if (!model.isLoading && (more || call.arguments == true)) {
                    host.rssSource?.let {
                        errorMessage = null
                        more = true
                        model.loadMore(it)
                    }
                }
                publish()
            }
            "read", "image" -> {
                val item = items.firstOrNull { it.link == call.argument<String>("link") } ?: return null
                if (call.method == "image") {
                    return requireContext().readerImage(item.origin, item.image,
                        call.argument<Int>("width")!!, call.argument<Int>("height")!!)
                }
                host.read(item)
                startActivity<ReadRssActivity> {
                    putExtra("title", item.title)
                    putExtra("origin", item.origin)
                    putExtra("link", item.link)
                }
            }
            else -> error("Unknown RSS article action")
        }
        return null
    }
}
