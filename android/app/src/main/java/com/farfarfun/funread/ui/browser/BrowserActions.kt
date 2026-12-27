package com.farfarfun.funread.ui.browser

import android.content.res.Configuration
import android.os.Bundle
import android.webkit.WebView
import android.view.MotionEvent
import android.view.View
import android.widget.FrameLayout
import androidx.fragment.app.FragmentActivity
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.updateLayoutParams
import androidx.fragment.app.FragmentManager
import androidx.lifecycle.ViewModel
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.base.chooseOption
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.ui.login.WebViewLoginFragment
import com.farfarfun.funread.ui.rss.read.ReadRssActivity
import com.farfarfun.funread.ui.rss.read.VisibleWebView
import com.farfarfun.funread.utils.setOnApplyWindowInsetsListenerCompat
import io.flutter.embedding.android.TransparencyMode
import io.flutter.plugin.common.MethodCall

abstract class WebActivity<VM : ViewModel> : VMBaseActivity<VM>() {
    protected val webView by lazy(LazyThreadSafetyMode.NONE) { VisibleWebView(this) }
    protected val customWebView by lazy(LazyThreadSafetyMode.NONE) { FrameLayout(this) }
    protected val webContent by lazy(LazyThreadSafetyMode.NONE) { webView.withBrowserActions() }
    final override val screenRoot by lazy(LazyThreadSafetyMode.NONE) {
        FrameLayout(this).apply {
            addView(webContent)
            addView(customWebView)
        }
    }
}

internal fun WebView.withBrowserActions() = FrameLayout(context).apply {
    addView(this@withBrowserActions.apply { id = R.id.web_view })
    addView(WebOverlay(this@withBrowserActions).apply { id = R.id.browser_actions })
}

// A gesture that starts in the document stays with WebView, including pinch and text selection.
private class WebOverlay(val web: WebView) : FrameLayout(web.context) {
    var noticeTop = Int.MAX_VALUE
    var toolbarBottom = 0

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        if (event.actionMasked == MotionEvent.ACTION_DOWN &&
            event.y >= toolbarBottom && event.y < noticeTop) return false
        return super.dispatchTouchEvent(event)
    }
}

class BrowserActions : ReaderPane("browserActions") {
    companion object {
        fun attach(manager: FragmentManager, title: String?): BrowserActions {
            val panel = manager.findFragmentById(R.id.browser_actions) as? BrowserActions
                ?: BrowserActions().also { manager.beginTransaction().add(R.id.browser_actions, it).commitNow() }
            panel.updateTitle(title)
            return panel
        }
    }

    private var title = ""
    private var ready = false
    private var star = ""
    private var playing = false
    private var progress = 0
    private var hidden = false
    private var inset = 0
    private var bar = 0
    private var overlay: WebOverlay? = null
    private var noticeId = 0L
    private var notice: Map<String, Any?>? = null
    private var confirm: (() -> Unit)? = null

    override val labels = mapOf(
        "more" to R.string.more_options,
        "share" to R.string.share, "read" to R.string.read_aloud, "stop" to R.string.aloud_stop,
        "refresh" to R.string.refresh, "save" to R.string.out_favorites, "saved" to R.string.in_favorites
    )
    override fun shouldAttachEngineToActivity() = false
    override fun getTransparencyMode() = TransparencyMode.transparent

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        val container = view.parent as? WebOverlay ?: checkNotNull(
            (parentFragment?.view ?: requireActivity().window.decorView).findViewById<WebOverlay>(R.id.browser_actions)
        )
        overlay = container
        container.setOnApplyWindowInsetsListenerCompat { _, window ->
            inset = window.getInsets(WindowInsetsCompat.Type.systemBars()).top
            layout()
            window
        }
        layout()
        container.requestApplyInsets()
    }

    private fun dimensions() = listOf(inset, if (hidden) 0 else bar, resources.configuration.screenWidthDp)

    private fun layout() {
        val container = overlay ?: return
        val web = container.web
        val attrs = requireContext().obtainStyledAttributes(intArrayOf(android.R.attr.actionBarSize))
        bar = try { attrs.getDimensionPixelSize(0, 0) } finally { attrs.recycle() }
        val top = if (hidden) 0 else bar + inset
        container.toolbarBottom = top
        if ((web.layoutParams as FrameLayout.LayoutParams).topMargin != top) {
            web.updateLayoutParams<FrameLayout.LayoutParams> { topMargin = top }
        }
        if (ready) channel.invokeMethod("dimensions", dimensions())
    }

    fun fullScreen(value: Boolean) {
        hidden = value
        layout()
    }

    fun progress(value: Int) {
        progress = value
        if (ready) channel.invokeMethod("progress", value)
    }

    fun notice(text: String, label: String? = null, accept: (() -> Unit)? = null) {
        confirm = accept
        noticeId++
        notice = mapOf("id" to noticeId, "text" to text, "label" to label)
        if (ready) channel.invokeMethod("notice", notice)
    }

    fun dismissNotice() {
        notice = null
        confirm = null
        overlay?.noticeTop = Int.MAX_VALUE
        if (ready) channel.invokeMethod("notice", null)
    }

    fun updateTitle(value: String?) {
        title = value.orEmpty()
        if (ready) channel.invokeMethod("title", title)
    }

    fun updateStar(visible: Boolean, saved: Boolean) {
        star = if (!visible) "" else if (saved) "saved" else "save"
        if (ready) channel.invokeMethod("star", star)
    }

    fun updateSpeech(value: Boolean) {
        playing = value
        if (ready) channel.invokeMethod("playing", value)
    }

    override fun settings(): Map<String, Any> {
        ready = true
        val config = mutableMapOf<String, Any>(
            "title" to title, "ink" to AppConfig.isEInkMode, "login" to (parentFragment is WebViewLoginFragment),
            "progress" to progress, "dimensions" to dimensions()
        )
        notice?.let { config["notice"] = it }
        if (requireActivity() is ReadRssActivity) return config + mapOf(
            "star" to star, "playing" to playing,
            "share" to requireContext().drawableBytes(R.drawable.ic_share),
            "read" to requireContext().drawableBytes(R.drawable.ic_volume_up),
            "stop" to requireContext().drawableBytes(R.drawable.ic_stop_black_24dp),
            "refresh" to requireContext().drawableBytes(R.drawable.ic_refresh_black_24dp),
            "saved" to requireContext().drawableBytes(R.drawable.ic_star),
            "save" to requireContext().drawableBytes(R.drawable.ic_star_border)
        )
        if (parentFragment == null) config["subtitle"] = requireActivity().intent.getStringExtra("sourceName").orEmpty()
        config["check"] = requireContext().drawableBytes(R.drawable.ic_check)
        return config
    }

    override suspend fun handle(call: MethodCall) {
        when (call.method) {
            "noticeTop", "dismiss", "accept" -> {
                if (notice == null || call.argument<Number>("id")?.toLong() != noticeId) return
                if (call.method == "noticeTop") {
                    overlay?.noticeTop = call.argument<Int>("top") ?: Int.MAX_VALUE
                } else {
                    val action = confirm
                    dismissNotice()
                    if (call.method == "accept") action?.invoke()
                }
            }
            "back" -> requireActivity().finishAfterTransition()
            "more" -> requireActivity().openOptionsMenu()
            "confirm" -> (parentFragment as? WebViewLoginFragment)?.confirmLogin()
                ?: (activity as? WebViewActivity)?.confirmBrowser()
            else -> (activity as? ReadRssActivity)?.run {
                when (call.method) {
                    "refresh" -> refreshArticle()
                    "favorite" -> favoriteArticle()
                    "share" -> shareArticle()
                    "speech" -> readAloud()
                    else -> Unit
                }
            }
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        layout()
    }

    override fun onDestroyView() {
        ready = false
        dismissNotice()
        overlay?.let { androidx.core.view.ViewCompat.setOnApplyWindowInsetsListener(it, null) }
        overlay = null
        super.onDestroyView()
    }
}

internal fun FragmentActivity.showBrowserMenu(actions: Map<Int, () -> Unit>) {
    val opened = intent
    chooseOption(R.string.more_menu, actions.keys.map { getString(it) }) { index ->
        if (intent === opened) actions.values.elementAtOrNull(index)?.invoke()
    }
}
