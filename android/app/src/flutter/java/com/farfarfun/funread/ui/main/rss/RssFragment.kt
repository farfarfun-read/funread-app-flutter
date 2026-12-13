package com.farfarfun.funread.ui.main.rss

import android.os.Bundle
import android.view.View
import androidx.fragment.app.viewModels
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import com.farfarfun.funread.R
import com.farfarfun.funread.base.readerChannel
import com.farfarfun.funread.base.readerImage
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.ui.main.MainFragmentInterface
import com.farfarfun.funread.ui.rss.article.RssSortActivity
import com.farfarfun.funread.ui.rss.favorites.RssFavoritesActivity
import com.farfarfun.funread.ui.rss.read.ReadRssActivity
import com.farfarfun.funread.ui.rss.source.edit.RssSourceEditActivity
import com.farfarfun.funread.ui.rss.source.manage.RssSourceActivity
import com.farfarfun.funread.ui.rss.subscription.RuleSubActivity
import com.farfarfun.funread.utils.openUrl
import com.farfarfun.funread.utils.startActivity
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.android.RenderMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.launch

class RssFragment() : FlutterFragment(), MainFragmentInterface {
    constructor(position: Int) : this() {
        requireArguments().putInt("position", position)
        requireArguments().putBoolean(ARG_SHOULD_AUTOMATICALLY_HANDLE_ON_BACK_PRESSED, true)
    }

    override val position: Int? get() = arguments?.getInt("position")
    override fun getInitialRoute() = "/rss"
    override fun getRenderMode() = RenderMode.texture

    private val model by viewModels<RssViewModel>()
    private val query = MutableStateFlow("")
    private var sources = emptyMap<String, RssSource>()
    private lateinit var channel: MethodChannel

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val labels = mapOf(
            "title" to R.string.rss, "group" to R.string.group, "favorites" to R.string.favorite,
            "settings" to R.string.setting, "rules" to R.string.rule_subscription,
            "top" to R.string.to_top, "edit" to R.string.edit, "disable" to R.string.disable_source,
            "prompt" to R.string.draw, "confirm" to R.string.sure_del,
            "yes" to R.string.yes, "no" to R.string.no
        )
        channel = requireContext().readerChannel(flutterEngine, lifecycleScope, "rss", labels, handle = ::handle)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        channel.setMethodCallHandler(null)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        viewLifecycleOwner.lifecycleScope.launch {
            viewLifecycleOwner.repeatOnLifecycle(Lifecycle.State.RESUMED) {
                val dao = appDb.rssSourceDao
                query.collectLatest { key ->
                    val rows = when {
                        key.isEmpty() -> dao.flowEnabled()
                        key.startsWith("group:") -> dao.flowEnabledByGroup(key.substringAfter("group:"))
                        else -> dao.flowEnabled(key)
                    }
                    rows.combine(dao.flowEnabledGroups()) { list, groups -> list to groups }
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

    private suspend fun handle(call: MethodCall): Any? {
        when (call.method) {
            "query" -> query.value = call.arguments as String
            "rules" -> startActivity<RuleSubActivity>()
            "favorites" -> startActivity<RssFavoritesActivity>()
            "settings" -> startActivity<RssSourceActivity>()
            else -> {
                val source = sources[call.arguments as String] ?: return null
                when (call.method) {
                    "icon" -> return requireContext().readerImage(source.sourceUrl, source.sourceIcon, 50, 50)
                    "top" -> model.topSource(source)
                    "edit" -> startActivity<RssSourceEditActivity> { putExtra("sourceUrl", source.sourceUrl) }
                    "disable" -> model.disable(source)
                    "delete" -> model.del(source)
                    "open" -> openRss(source)
                    else -> error("Unknown action")
                }
            }
        }
        return null
    }

    private fun openRss(source: RssSource) {
        if (!source.singleUrl) {
            startActivity<RssSortActivity> { putExtra("url", source.sourceUrl) }
            return
        }
        model.getSingleUrl(source) { url ->
            if (url.startsWith("http", true)) {
                startActivity<ReadRssActivity> {
                    putExtra("title", source.sourceName)
                    putExtra("origin", url)
                }
            } else {
                context?.openUrl(url)
            }
        }
    }
}
