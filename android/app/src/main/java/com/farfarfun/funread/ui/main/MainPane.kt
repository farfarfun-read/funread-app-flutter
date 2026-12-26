package com.farfarfun.funread.ui.main

import android.os.Bundle
import android.os.SystemClock
import android.view.View
import androidx.lifecycle.Lifecycle
import com.farfarfun.funread.ui.main.bookshelf.ShelfHost
import com.farfarfun.funread.ui.main.explore.ExploreFragment
import com.farfarfun.funread.ui.main.my.MyFragment
import com.farfarfun.funread.ui.main.rss.RssFragment
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.lib.theme.getSecondaryTextColor
import com.farfarfun.funread.utils.ColorUtils
import io.flutter.plugin.common.MethodCall

class MainPane : ReaderPane("navigation") {
    private val tabs = listOf("shelf", "explore", "rss", "my")
    private var lastTap = 0L
    internal val shelf get() = childFragmentManager.findFragmentByTag("shelf") as? ShelfHost
    private val host get() = requireActivity() as MainActivity
    override val labels = mapOf("0" to R.string.bookshelf, "1" to R.string.discovery,
        "2" to R.string.rss, "3" to R.string.my)

    private fun snapshot() = mapOf("pages" to host.pages, "selected" to host.selectedPage,
        "pending" to host.pendingBooks)

    override fun settings(): Map<String, Any> = with(requireContext()) {
        val background = bottomBackground
        mapOf(
            "state" to snapshot(), "bar" to background, "eInk" to AppConfig.isEInkMode,
            "inactive" to getSecondaryTextColor(ColorUtils.isColorLight(background)),
            "icons" to listOf(R.drawable.ic_bottom_books_e, R.drawable.ic_bottom_explore_e,
                R.drawable.ic_bottom_rss_feed_e, R.drawable.ic_bottom_person_e).map { drawableBytes(it) },
            "active" to listOf(R.drawable.ic_bottom_books_s, R.drawable.ic_bottom_explore_s,
                R.drawable.ic_bottom_rss_feed_s, R.drawable.ic_bottom_person_s).map { drawableBytes(it) }
        )
    }

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        syncTabs()
    }

    override fun onResume() {
        super.onResume()
        update()
    }

    private fun syncTabs() {
        val manager = childFragmentManager
        if (manager.isStateSaved) return
        val transaction = manager.beginTransaction()
        for ((id, name) in tabs.withIndex()) {
            val tab = manager.findFragmentByTag(name)
            if (id !in host.pages) {
                if (tab != null) transaction.remove(tab)
                continue
            }
            val current = tab ?: when (id) {
                0 -> ShelfHost()
                1 -> ExploreFragment()
                2 -> RssFragment()
                else -> MyFragment()
            }.also { transaction.add(it, name) }
            transaction.setMaxLifecycle(current,
                if (id == host.selectedPage) Lifecycle.State.RESUMED else Lifecycle.State.STARTED)
        }
        transaction.commitNow()
        shelf?.refreshStyle()
    }

    override suspend fun handle(call: MethodCall) {
        require(call.method == "select" || call.method == "swipe")
        val id = call.arguments as Int
        if (id !in host.pages) {
            publish()
            return
        }
        if (id != host.selectedPage) {
            lastTap = 0L
            host.selectPage(id)
        } else if (call.method == "select") {
            val now = SystemClock.elapsedRealtime()
            if (now - lastTap <= 300L) {
                if (id == 0) shelf?.gotoTop()
                if (id == 1) (childFragmentManager.findFragmentByTag("explore") as? ExploreFragment)?.compressExplore()
            }
            lastTap = now
        }
    }

    fun update() {
        if (view == null) return
        syncTabs()
        publish()
    }

    fun publish() {
        if (view != null) channel.invokeMethod("update", snapshot())
    }
}
