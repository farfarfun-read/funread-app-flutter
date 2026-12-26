package com.farfarfun.funread.ui.main.rss

import android.os.Bundle
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderTab
import com.farfarfun.funread.base.readerImage
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.api.subscriptionRows
import com.farfarfun.funread.api.moveRssSources
import com.farfarfun.funread.api.enableRssSources
import com.farfarfun.funread.api.deleteSubscription
import com.farfarfun.funread.api.singleFeed
import com.farfarfun.funread.api.matchesEditor
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.ui.rss.article.RssSortActivity
import com.farfarfun.funread.ui.rss.favorites.RssFavoritesActivity
import com.farfarfun.funread.ui.rss.read.ReadRssActivity
import com.farfarfun.funread.ui.rss.source.edit.RssSourceEditActivity
import com.farfarfun.funread.ui.rss.source.manage.RssSourceActivity
import com.farfarfun.funread.ui.rss.subscription.RuleSubActivity
import com.farfarfun.funread.utils.openUrl
import com.farfarfun.funread.utils.startActivity
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.launch
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

class RssFragment : ReaderTab() {
    private val query = MutableStateFlow<String?>(null)
    private var sources = emptyMap<String, RssSource>()
    override val labels = mapOf(
        "title" to R.string.rss, "group" to R.string.group, "favorites" to R.string.favorite,
        "settings" to R.string.setting, "rules" to R.string.rule_subscription,
        "top" to R.string.to_top, "edit" to R.string.edit, "disable" to R.string.disable_source,
        "prompt" to R.string.draw, "confirm" to R.string.sure_del,
        "yes" to R.string.yes, "no" to R.string.no
    )

    override fun settings(): Map<String, Any> {
        // Flutter installs the listener before requesting the first snapshot.
        query.value = ""
        return emptyMap()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.RESUMED) {
                query.filterNotNull().collectLatest { key ->
                    subscriptionRows(key)
                        .catch { AppLog.put("订阅界面更新数据出错", it) }
                        .collect { (list, groups) ->
                            sources = list.associateBy { it.sourceUrl }
                            val items = list.map {
                                mapOf("key" to it.sourceUrl, "name" to it.sourceName,
                                    "icon" to it.sourceIcon.takeIf(String::isNotEmpty)?.hashCode())
                            }
                            channel.invokeMethod("update", mapOf("items" to items, "groups" to groups))
                        }
                }
            }
        }
    }

    override fun onPause() {
        channel.invokeMethod("blur", null)
        super.onPause()
    }

    override suspend fun handle(call: MethodCall): Any? {
        when (call.method) {
            "query" -> query.value = call.arguments as String
            "rules" -> startActivity<RuleSubActivity>()
            "favorites" -> startActivity<RssFavoritesActivity>()
            "settings" -> startActivity<RssSourceActivity>()
            else -> {
                val source = sources[call.arguments as String] ?: return null
                when (call.method) {
                    "icon" -> return requireContext().readerImage(source.sourceUrl, source.sourceIcon, 50, 50)
                    "top" -> withContext(IO) { moveRssSources(arrayOf(source), true) }
                    "edit" -> startActivity<RssSourceEditActivity> { putExtra("sourceUrl", source.sourceUrl) }
                    "disable" -> withContext(IO) { enableRssSources(listOf(source), false) }
                    "delete" -> withContext(IO) { deleteSubscription(source) }
                    "open" -> openRss(source)
                    else -> error("Unknown action")
                }
            }
        }
        return null
    }

    private suspend fun openRss(source: RssSource) {
        if (!source.singleUrl) {
            startActivity<RssSortActivity> { putExtra("url", source.sourceUrl) }
            return
        }
        val target = withTimeoutOrNull(10_000) { withContext(IO) { singleFeed(source) } }
            ?: error(getString(R.string.timeout))
        if (!isResumed || sources[source.sourceUrl]?.matchesEditor(source) != true) return
        if (target.internalReader) {
            startActivity<ReadRssActivity> {
                putExtra("title", source.sourceName)
                putExtra("origin", target.url)
                putExtra("sourceUrl", source.sourceUrl)
            }
        } else {
            context?.openUrl(target.url)
        }
    }
}
