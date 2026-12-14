package com.farfarfun.funread.ui.browser

import androidx.core.view.doOnAttach
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.help.config.AppConfig
import androidx.appcompat.app.AppCompatActivity
import com.farfarfun.funread.ui.rss.read.ReadRssActivity
import com.farfarfun.funread.ui.widget.TitleBar
import io.flutter.plugin.common.MethodCall

internal const val flutterBrowserActions = true

internal fun AppCompatActivity.attachBrowserActions(bar: TitleBar, title: String?) {
    layoutInflater.inflate(R.layout.browser_actions, bar.toolbar, true)
    bar.toolbar.doOnAttach { supportActionBar?.setDisplayShowTitleEnabled(false) }
    if (supportFragmentManager.findFragmentById(R.id.browser_actions) == null) {
        supportFragmentManager.beginTransaction().add(R.id.browser_actions, BrowserActions()).commitNow()
    }
    updateBrowserTitle(bar, title)
}

internal fun AppCompatActivity.updateBrowserTitle(bar: TitleBar, title: String?) {
    val panel = supportFragmentManager.findFragmentById(R.id.browser_actions) as? BrowserActions
    if (panel == null) bar.title = title else panel.updateTitle(title.orEmpty())
}

class BrowserActions : ReaderPane("browserActions") {
    private var title = ""
    private var ready = false
    private var star = ""
    override val labels = mapOf(
        "refresh" to R.string.refresh, "save" to R.string.out_favorites, "saved" to R.string.in_favorites
    )
    override fun shouldAttachEngineToActivity() = false

    fun updateTitle(value: String) {
        title = value
        if (ready) channel.invokeMethod("title", value)
    }

    fun updateStar(value: String) {
        star = value
        if (ready) channel.invokeMethod("star", value)
    }

    override fun settings(): Map<String, Any> {
        ready = true
        if (requireActivity() is ReadRssActivity) return mapOf(
            "title" to title, "star" to star, "ink" to AppConfig.isEInkMode,
            "refresh" to requireContext().drawableBytes(R.drawable.ic_refresh_black_24dp),
            "saved" to requireContext().drawableBytes(R.drawable.ic_star),
            "save" to requireContext().drawableBytes(R.drawable.ic_star_border)
        )
        return mapOf(
            "title" to title,
            "subtitle" to requireActivity().intent.getStringExtra("sourceName").orEmpty(),
            "ink" to AppConfig.isEInkMode,
            "check" to requireContext().drawableBytes(R.drawable.ic_check)
        )
    }

    override suspend fun handle(call: MethodCall) {
        when (val host = requireActivity()) {
            is WebViewActivity -> if (call.method == "confirm") host.confirmBrowser()
            is ReadRssActivity -> when (call.method) {
                "refresh" -> host.refreshArticle()
                "favorite" -> host.favoriteArticle()
            }
        }
    }

    override fun onDestroyView() {
        ready = false
        super.onDestroyView()
    }
}

internal fun ReadRssActivity.updateArticleStar(visible: Boolean, saved: Boolean) {
    val panel = supportFragmentManager.findFragmentById(R.id.browser_actions) as? BrowserActions
    panel?.updateStar(if (!visible) "" else if (saved) "saved" else "save")
}
