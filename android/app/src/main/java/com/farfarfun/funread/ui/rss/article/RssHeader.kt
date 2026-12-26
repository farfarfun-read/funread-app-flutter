package com.farfarfun.funread.ui.rss.article

import android.os.Bundle
import androidx.lifecycle.Lifecycle
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.help.config.AppConfig
import io.flutter.plugin.common.MethodCall

class RssHeaderPane : ReaderPane("rssSort") {
    internal var revision = 0
        private set
    private var ready = false
    private var state = emptyMap<String, Any>()
    override val labels = mapOf("more" to R.string.more_menu)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        revision = savedInstanceState?.getInt("rssRevision") ?: 0
    }

    override fun onSaveInstanceState(outState: Bundle) {
        outState.putInt("rssRevision", revision)
        super.onSaveInstanceState(outState)
    }

    override fun settings(): Map<String, Any> {
        ready = true
        return mapOf("state" to state, "ink" to AppConfig.isEInkMode)
    }

    fun update(title: String, tabs: List<Pair<String, String>>, index: Int) {
        revision++
        state = mapOf("title" to title, "tabs" to tabs.map { it.first }, "revision" to revision)
        select(tabs, index)
    }

    // Bind only the current category and its swipe neighbours. Tag the channels
    // with the revision so an old list cannot open an article in a different feed.
    fun select(tabs: List<Pair<String, String>>, index: Int) {
        val manager = childFragmentManager
        val transaction = manager.beginTransaction()
        val visible = (maxOf(0, index - 1)..minOf(index + 1, tabs.lastIndex))
            .associateWith { "articles/$revision/$it" }
        manager.fragments.filterIsInstance<RssArticlesFragment>().forEach {
            if (it.tag !in visible.values) transaction.remove(it)
        }
        for ((position, name) in visible) {
            val tab = manager.findFragmentByTag(name) ?: tabs[position].let { (title, url) ->
                RssArticlesFragment(title, url).also { transaction.add(it, name) }
            }
            transaction.setMaxLifecycle(tab,
                if (position == index) Lifecycle.State.RESUMED else Lifecycle.State.STARTED)
        }
        transaction.commitNow()
        state = state + ("index" to index)
        if (ready) channel.invokeMethod("update", state)
    }

    override suspend fun handle(call: MethodCall) {
        when (call.method) {
            "back" -> requireActivity().supportFinishAfterTransition()
            "more" -> requireActivity().openOptionsMenu()
            "tab" -> if (call.argument<Int>("revision") == revision && !childFragmentManager.isStateSaved) {
                (requireActivity() as RssSortActivity).selectTab(checkNotNull(call.argument<Int>("index")))
            }
            else -> error("Unknown RSS action")
        }
    }

    override fun onDestroyView() {
        ready = false
        super.onDestroyView()
    }
}
