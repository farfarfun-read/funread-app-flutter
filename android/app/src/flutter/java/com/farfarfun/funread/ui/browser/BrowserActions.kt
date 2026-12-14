package com.farfarfun.funread.ui.browser

import androidx.core.view.doOnAttach
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.ui.widget.TitleBar
import io.flutter.plugin.common.MethodCall

internal const val flutterBrowserActions = true

internal fun WebViewActivity.attachBrowserActions(bar: TitleBar, title: String) {
    layoutInflater.inflate(R.layout.browser_actions, bar.toolbar, true)
    bar.toolbar.doOnAttach { supportActionBar?.setDisplayShowTitleEnabled(false) }
    if (supportFragmentManager.findFragmentById(R.id.browser_actions) == null) {
        supportFragmentManager.beginTransaction().add(R.id.browser_actions, BrowserActions()).commitNow()
    }
    updateBrowserTitle(bar, title)
}

internal fun WebViewActivity.updateBrowserTitle(bar: TitleBar, title: String?) {
    val panel = supportFragmentManager.findFragmentById(R.id.browser_actions) as? BrowserActions
    if (panel == null) bar.title = title else panel.updateTitle(title.orEmpty())
}

class BrowserActions : ReaderPane("browserActions") {
    private var title = ""
    private var ready = false
    override val labels = emptyMap<String, Int>()
    override fun shouldAttachEngineToActivity() = false

    fun updateTitle(value: String) {
        title = value
        if (ready) channel.invokeMethod("title", value)
    }

    override fun settings(): Map<String, Any> {
        ready = true
        return mapOf(
            "title" to title,
            "subtitle" to requireActivity().intent.getStringExtra("sourceName").orEmpty(),
            "ink" to AppConfig.isEInkMode,
            "check" to requireContext().drawableBytes(R.drawable.ic_check)
        )
    }

    override suspend fun handle(call: MethodCall) {
        if (call.method == "confirm") (requireActivity() as WebViewActivity).confirmBrowser()
    }

    override fun onDestroyView() {
        ready = false
        super.onDestroyView()
    }
}
