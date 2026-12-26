package com.farfarfun.funread.ui.browser

import androidx.core.view.doOnAttach
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.chooseOption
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
    private var playing = false
    override val labels = mapOf(
        "more" to androidx.appcompat.R.string.abc_action_menu_overflow_description,
        "share" to R.string.share, "read" to R.string.read_aloud, "stop" to R.string.aloud_stop,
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

    fun updateSpeech(value: Boolean) {
        playing = value
        if (ready) channel.invokeMethod("playing", value)
    }

    override fun settings(): Map<String, Any> {
        ready = true
        if (requireActivity() is ReadRssActivity) return mapOf(
            "title" to title, "star" to star, "ink" to AppConfig.isEInkMode,
            "playing" to playing, "width" to resources.configuration.screenWidthDp,
            "share" to requireContext().drawableBytes(R.drawable.ic_share),
            "read" to requireContext().drawableBytes(R.drawable.ic_volume_up),
            "stop" to requireContext().drawableBytes(R.drawable.ic_stop_black_24dp),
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
        if (call.method == "more") {
            requireActivity().openOptionsMenu()
            return
        }
        when (val host = requireActivity()) {
            is WebViewActivity -> if (call.method == "confirm") host.confirmBrowser()
            is ReadRssActivity -> when (call.method) {
                "refresh" -> host.refreshArticle()
                "favorite" -> host.favoriteArticle()
                "share" -> host.browserAction(R.id.menu_share_it)
                "speech" -> host.browserAction(R.id.menu_aloud)
            }
        }
    }

    override fun onConfigurationChanged(newConfig: android.content.res.Configuration) {
        super.onConfigurationChanged(newConfig)
        if (ready) channel.invokeMethod("width", newConfig.screenWidthDp)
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

internal fun ReadRssActivity.updateBrowserSpeech(playing: Boolean) {
    (supportFragmentManager.findFragmentById(R.id.browser_actions) as? BrowserActions)?.updateSpeech(playing)
}

internal fun AppCompatActivity.showBrowserMenu() {
    val host = this
    val opened = intent
    val items = linkedMapOf<Int, Int>()
    when (host) {
        is WebViewActivity -> {
            items[R.id.menu_open_in_browser] = R.string.open_in_browser
            items[R.id.menu_copy_url] = R.string.copy_url
            items[R.id.menu_full_screen] = R.string.full_screen
            if (host.hasSource) {
                items[R.id.menu_disable_source] = R.string.disable_source
                items[R.id.menu_delete_source] = R.string.delete_source
            }
        }
        is ReadRssActivity -> {
            val width = resources.configuration.screenWidthDp
            if (width < 360) items[R.id.menu_share_it] = R.string.share
            if (width < 500) items[R.id.menu_aloud] = if (host.articleSpeaking) R.string.aloud_stop else R.string.read_aloud
            if (!host.getSource()?.loginUrl.isNullOrBlank()) items[R.id.menu_login] = R.string.login
            items[R.id.menu_browser_open] = R.string.open_in_browser
        }
        else -> return
    }
    chooseOption(R.string.more_menu, items.values.map { getString(it) }) { index ->
        if (intent !== opened) return@chooseOption
        val id = items.keys.elementAtOrNull(index) ?: return@chooseOption
        when (host) {
            is WebViewActivity -> host.browserAction(id)
            is ReadRssActivity -> host.browserAction(id)
            else -> Unit
        }
    }
}
