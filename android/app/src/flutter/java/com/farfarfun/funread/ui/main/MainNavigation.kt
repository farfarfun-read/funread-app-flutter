package com.farfarfun.funread.ui.main

import androidx.fragment.app.FragmentContainerView
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.lib.theme.getSecondaryTextColor
import com.farfarfun.funread.utils.ColorUtils
import io.flutter.plugin.common.MethodCall

internal class MainNavigation(host: MainActivity, bar: FragmentContainerView) {
    private val manager = host.supportFragmentManager
    private val pane = manager.findFragmentById(bar.id) as? NavigationPane ?: NavigationPane().also {
        manager.beginTransaction().replace(bar.id, it).commitNow()
    }

    init {
        bar.setBackgroundColor(host.bottomBackground)
    }

    fun update() = pane.update()
}

class NavigationPane : ReaderPane("navigation") {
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

    override suspend fun handle(call: MethodCall) {
        require(call.method == "select")
        host.selectPage(call.arguments as Int)
    }

    fun update() {
        if (view != null) channel.invokeMethod("update", snapshot())
    }
}
