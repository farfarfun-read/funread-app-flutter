package com.farfarfun.funread.ui.main.rss

import com.farfarfun.funread.R
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.ui.main.SourceTab
import com.farfarfun.funread.base.readerImage
import com.farfarfun.funread.api.moveRssSources
import com.farfarfun.funread.api.enableRssSources
import com.farfarfun.funread.api.deleteSubscription
import com.farfarfun.funread.api.singleFeed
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
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

class RssFragment : SourceTab("rssSources") {
    override val labels = mapOf(
        "title" to R.string.rss, "group" to R.string.group, "favorites" to R.string.favorite,
        "settings" to R.string.setting, "rules" to R.string.rule_subscription,
        "top" to R.string.to_top, "edit" to R.string.edit, "disable" to R.string.disable_source,
        "prompt" to R.string.draw, "confirm" to R.string.sure_del,
        "yes" to R.string.yes, "no" to R.string.no
    )

    override suspend fun handle(call: MethodCall): Any? {
        when (call.method) {
            "rules" -> startActivity<RuleSubActivity>()
            "favorites" -> startActivity<RssFavoritesActivity>()
            "settings" -> startActivity<RssSourceActivity>()
            else -> {
                val source = selected(call) { appDb.rssSourceDao.getByKey(it) }
                    ?.takeIf { it.enabled } ?: return null
                when (call.method) {
                    "icon" -> return requireContext().readerImage(source.sourceUrl, source.sourceIcon, 50, 50)
                    "top" -> withContext(IO) { moveRssSources(arrayOf(source), true) }
                    "edit" -> startActivity<RssSourceEditActivity> { putExtra("sourceUrl", source.sourceUrl) }
                    "disable" -> withContext(IO) { enableRssSources(listOf(source), false) }
                    "delete" -> withContext(IO) { deleteSubscription(source) }
                    "open" -> openRss(source, call)
                    else -> error("Unknown action")
                }
            }
        }
        return null
    }

    private suspend fun openRss(source: RssSource, call: MethodCall) {
        if (!source.singleUrl) {
            startActivity<RssSortActivity> { putExtra("url", source.sourceUrl) }
            return
        }
        val target = withTimeoutOrNull(10_000) { withContext(IO) { singleFeed(source) } }
            ?: error(getString(R.string.timeout))
        if (!isResumed || !current(call)) return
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
