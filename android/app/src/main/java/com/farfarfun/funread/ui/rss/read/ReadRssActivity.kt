package com.farfarfun.funread.ui.rss.read

import android.annotation.SuppressLint
import android.content.Intent
import android.content.pm.ActivityInfo
import android.content.res.Configuration
import android.net.Uri
import android.net.http.SslError
import android.os.Bundle
import android.os.SystemClock
import android.view.Menu
import android.view.MenuItem
import android.view.View
import android.view.WindowManager
import android.webkit.JavascriptInterface
import android.webkit.SslErrorHandler
import android.webkit.URLUtil
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.activity.addCallback
import androidx.activity.viewModels
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.size
import androidx.lifecycle.lifecycleScope
import com.script.rhino.runScriptWithContext
import com.farfarfun.funread.R
import com.farfarfun.funread.api.RssDocument
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.constant.AppConst.imagePathKey
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.databinding.ActivityRssReadBinding
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.http.CookieManager
import com.farfarfun.funread.lib.dialogs.SelectItem
import com.farfarfun.funread.lib.dialogs.alert
import com.farfarfun.funread.lib.dialogs.selector
import com.farfarfun.funread.lib.theme.accentColor
import com.farfarfun.funread.lib.theme.primaryTextColor
import com.farfarfun.funread.model.Download
import com.farfarfun.funread.ui.association.OnLineImportActivity
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.ui.login.SourceLoginActivity
import com.farfarfun.funread.ui.rss.favorites.RssFavoritesDialog
import com.farfarfun.funread.utils.ACache
import com.farfarfun.funread.utils.NetworkUtils
import com.farfarfun.funread.utils.gone
import com.farfarfun.funread.utils.invisible
import com.farfarfun.funread.utils.isTrue
import com.farfarfun.funread.utils.keepScreenOn
import com.farfarfun.funread.utils.WebPage
import com.farfarfun.funread.utils.WebTarget
import com.farfarfun.funread.utils.longSnackbar
import com.farfarfun.funread.utils.openUrl
import com.farfarfun.funread.utils.setDarkeningAllowed
import com.farfarfun.funread.utils.setOnApplyWindowInsetsListenerCompat
import com.farfarfun.funread.utils.setTintMutate
import com.farfarfun.funread.utils.share
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.splitNotBlank
import com.farfarfun.funread.utils.startActivity
import com.farfarfun.funread.utils.textArray
import com.farfarfun.funread.utils.toastOnUi
import com.farfarfun.funread.utils.toggleSystemBar
import com.farfarfun.funread.utils.handleWebBack
import com.farfarfun.funread.ui.browser.attachBrowserActions
import com.farfarfun.funread.ui.browser.flutterBrowserActions
import com.farfarfun.funread.ui.browser.updateArticleStar
import com.farfarfun.funread.ui.browser.updateBrowserTitle
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import com.farfarfun.funread.utils.visible
import kotlinx.coroutines.launch
import com.farfarfun.funread.help.http.webViewContent
import org.jsoup.Jsoup
import splitties.views.bottomPadding
import java.io.ByteArrayInputStream
import java.net.URLDecoder
import java.util.regex.PatternSyntaxException

/**
 * rss阅读界面
 */
class ReadRssActivity : VMBaseActivity<ActivityRssReadBinding, ReadRssViewModel>(),
    RssFavoritesDialog.Callback {

    override val binding by viewBinding(ActivityRssReadBinding::inflate)
    override val viewModel by viewModels<ReadRssViewModel>()

    private var clearPreviousPage = false
    private var starMenuItem: MenuItem? = null
    private var ttsMenuItem: MenuItem? = null
    private var customWebViewCallback: WebChromeClient.CustomViewCallback? = null
    private val selectImageDir = registerForActivityResult(HandleFileContract()) {
        it.uri?.let { uri ->
            ACache.get().put(imagePathKey, uri.toString())
            viewModel.saveImage(it.value, uri)
        }
    }
    private val rssJsExtensions by lazy { RssJsExtensions(this) }

    fun getSource(): RssSource? {
        return viewModel.rssSource
    }

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        viewModel.upStarMenuData.observe(this) { upStarMenu() }
        viewModel.upTtsMenuData.observe(this) { upTtsMenu(it) }
        attachBrowserActions(binding.titleBar, intent.getStringExtra("title"))
        initView()
        initWebView()
        initLiveData()
        viewModel.initData(intent)
        onBackPressedDispatcher.addCallback(this) {
            val handled = binding.webView.handleWebBack(
                binding.customWebView.size > 0, customWebViewCallback
            )
            if (!handled) finish()
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        supportFragmentManager.fragments.filterIsInstance<RssFavoritesDialog>()
            .forEach { it.dismissAllowingStateLoss() }
        viewModel.tts?.stop()
        customWebViewCallback?.onCustomViewHidden()
        clearPreviousPage = true
        binding.webView.stopLoading()
        binding.webView.loadUrl("about:blank")
        binding.webView.clearHistory()
        updateBrowserTitle(binding.titleBar, intent.getStringExtra("title"))
        viewModel.initData(intent)
    }

    @Suppress("DEPRECATION")
    @SuppressLint("SwitchIntDef")
    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        when (newConfig.orientation) {
            Configuration.ORIENTATION_LANDSCAPE -> {
                window.clearFlags(WindowManager.LayoutParams.FLAG_FORCE_NOT_FULLSCREEN)
                window.addFlags(WindowManager.LayoutParams.FLAG_FULLSCREEN)
            }

            Configuration.ORIENTATION_PORTRAIT -> {
                window.clearFlags(WindowManager.LayoutParams.FLAG_FULLSCREEN)
                window.addFlags(WindowManager.LayoutParams.FLAG_FORCE_NOT_FULLSCREEN)
            }
        }
    }

    override fun onCompatCreateOptionsMenu(menu: Menu): Boolean {
        menuInflater.inflate(R.menu.rss_read, menu)
        if (flutterBrowserActions) {
            // Preserve both action slots when AppCompat places share and read-aloud.
            menu.findItem(R.id.menu_rss_refresh).setActionView(android.widget.Space(this))
            menu.findItem(R.id.menu_rss_star).setActionView(android.widget.Space(this))
        }
        return super.onCompatCreateOptionsMenu(menu)
    }

    override fun onPrepareOptionsMenu(menu: Menu): Boolean {
        starMenuItem = menu.findItem(R.id.menu_rss_star)
        ttsMenuItem = menu.findItem(R.id.menu_aloud)
        upStarMenu()
        return super.onPrepareOptionsMenu(menu)
    }

    override fun onMenuOpened(featureId: Int, menu: Menu): Boolean {
        menu.findItem(R.id.menu_login)?.isVisible = !viewModel.rssSource?.loginUrl.isNullOrBlank()
        return super.onMenuOpened(featureId, menu)
    }

    override fun onCompatOptionsItemSelected(item: MenuItem): Boolean {
        when (item.itemId) {
            R.id.menu_rss_refresh -> refreshArticle()
            R.id.menu_rss_star -> favoriteArticle()
            R.id.menu_share_it -> {
                binding.webView.url?.let {
                    share(it)
                } ?: viewModel.rssArticle?.let {
                    share(it.link)
                } ?: toastOnUi(R.string.null_url)
            }

            R.id.menu_aloud -> readAloud()
            R.id.menu_login -> startActivity<SourceLoginActivity> {
                putExtra("type", "rssSource")
                putExtra("key", viewModel.rssSource?.sourceUrl)
            }

            R.id.menu_browser_open -> binding.webView.url?.let {
                openUrl(it)
            } ?: toastOnUi("url null")
        }
        return super.onCompatOptionsItemSelected(item)
    }

    override fun updateFavorite(title: String?, group: String?) {
        viewModel.updateFavorite(title, group)
    }

    override fun deleteFavorite() {
        viewModel.delFavorite()
    }

    private class RssThemeJsBridge {
        @JavascriptInterface
        fun isNightTheme(): Boolean {
            return AppConfig.isNightTheme
        }
    }

    private fun initView() {
        binding.root.setOnApplyWindowInsetsListenerCompat { view, windowInsets ->
            val typeMask = WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.ime()
            val insets = windowInsets.getInsets(typeMask)
            view.bottomPadding = insets.bottom
            windowInsets
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun initWebView() {
        binding.progressBar.fontColor = accentColor
        binding.webView.webChromeClient = CustomWebChromeClient()
        binding.webView.webViewClient = CustomWebViewClient()
        binding.webView.settings.apply {
            mixedContentMode = WebSettings.MIXED_CONTENT_ALWAYS_ALLOW
            domStorageEnabled = true
            allowFileAccess = false
            allowContentAccess = true
            builtInZoomControls = true
            displayZoomControls = false
            setDarkeningAllowed(AppConfig.isNightTheme)
        }
        binding.webView.addJavascriptInterface(RssThemeJsBridge(), "thisActivity")
        binding.webView.setOnLongClickListener {
            val hitTestResult = binding.webView.hitTestResult
            if (hitTestResult.type == WebView.HitTestResult.IMAGE_TYPE ||
                hitTestResult.type == WebView.HitTestResult.SRC_IMAGE_ANCHOR_TYPE
            ) {
                hitTestResult.extra?.let { webPic ->
                    selector(
                        arrayListOf(
                            SelectItem(getString(R.string.action_save), "save"),
                            SelectItem(getString(R.string.select_folder), "selectFolder")
                        )
                    ) { _, charSequence, _ ->
                        when (charSequence.value) {
                            "save" -> saveImage(webPic)
                            "selectFolder" -> selectSaveFolder(null)
                        }
                    }
                    return@setOnLongClickListener true
                }
            }
            return@setOnLongClickListener false
        }
        binding.webView.setDownloadListener { url, _, contentDisposition, _, _ ->
            var fileName = URLUtil.guessFileName(url, contentDisposition, null)
            fileName = URLDecoder.decode(fileName, "UTF-8")
            binding.llView.longSnackbar(fileName, getString(R.string.action_download)) {
                Download.start(this, url, fileName)
            }
        }

    }

    private fun saveImage(webPic: String) {
        val path = ACache.get().getAsString(imagePathKey)
        if (path.isNullOrEmpty()) {
            selectSaveFolder(webPic)
        } else {
            viewModel.saveImage(webPic, Uri.parse(path))
        }
    }

    private fun selectSaveFolder(webPic: String?) {
        val default = arrayListOf<SelectItem<Int>>()
        val path = ACache.get().getAsString(imagePathKey)
        if (!path.isNullOrEmpty()) {
            default.add(SelectItem(path, -1))
        }
        selectImageDir.launch {
            otherActions = default
            value = webPic
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun initLiveData() {
        viewModel.document.observe(this) { document ->
            document ?: return@observe
            val page = viewModel.page ?: return@observe
            val web = binding.webView
            web.settings.javaScriptEnabled = viewModel.rssSource?.enableJs == true
            when (document) {
                is RssDocument.Html -> {
                    val url = NetworkUtils.getAbsoluteURL(page.origin, page.link)
                    val html = viewModel.clHtml(document.text)
                    web.settings.userAgentString = viewModel.headerMap[AppConst.UA_NAME] ?: AppConfig.userAgent
                    if (viewModel.rssSource?.loadWithBaseUrl == true) {
                        web.loadDataWithBaseURL(url, html, "text/html", "utf-8", url)
                    } else {
                        web.loadDataWithBaseURL(null, html, "text/html;charset=utf-8", "utf-8", url)
                    }
                }
                is RssDocument.Link -> {
                    val request = document.request
                    CookieManager.applyToWebView(request.url)
                    web.settings.userAgentString = request.getUserAgent()
                    web.loadUrl(request.url, request.headerMap)
                }
            }
        }
    }

    internal fun refreshArticle() {
        viewModel.refresh { binding.webView.reload() }
    }

    internal fun favoriteArticle() {
        if (!viewModel.isFavorite) viewModel.addFavorite()
        viewModel.rssArticle?.let { showDialogFragment(RssFavoritesDialog(it)) }
    }

    private fun upStarMenu() {
        updateArticleStar(viewModel.rssArticle != null, viewModel.isFavorite)
        starMenuItem?.isVisible = viewModel.rssArticle != null
        if (viewModel.isFavorite) {
            starMenuItem?.setIcon(R.drawable.ic_star)
            starMenuItem?.setTitle(R.string.in_favorites)
        } else {
            starMenuItem?.setIcon(R.drawable.ic_star_border)
            starMenuItem?.setTitle(R.string.out_favorites)
        }
        starMenuItem?.icon?.setTintMutate(primaryTextColor)
    }

    private fun upTtsMenu(isPlaying: Boolean) {
        lifecycleScope.launch {
            if (isPlaying) {
                ttsMenuItem?.setIcon(R.drawable.ic_stop_black_24dp)
                ttsMenuItem?.setTitle(R.string.aloud_stop)
            } else {
                ttsMenuItem?.setIcon(R.drawable.ic_volume_up)
                ttsMenuItem?.setTitle(R.string.read_aloud)
            }
            ttsMenuItem?.icon?.setTintMutate(primaryTextColor)
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun readAloud() {
        if (viewModel.tts?.isSpeaking == true) {
            viewModel.tts?.stop()
            upTtsMenu(false)
        } else {
            val page = viewModel.page ?: return
            binding.webView.settings.javaScriptEnabled = true
            binding.webView.evaluateJavascript("document.documentElement.outerHTML") {
                if (page !== viewModel.page) return@evaluateJavascript
                val html = webViewContent(it)
                viewModel.readAloud(
                    Jsoup.parse(html)
                        .textArray()
                        .joinToString("\n")
                )
            }
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        binding.webView.destroy()
    }

    inner class CustomWebChromeClient : WebChromeClient() {

        override fun onProgressChanged(view: WebView?, newProgress: Int) {
            super.onProgressChanged(view, newProgress)
            binding.progressBar.setDurProgress(newProgress)
            binding.progressBar.gone(newProgress == 100)
        }

        override fun onShowCustomView(view: View?, callback: CustomViewCallback?) {
            requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_SENSOR
            binding.llView.invisible()
            binding.customWebView.addView(view)
            customWebViewCallback = callback
            keepScreenOn(true)
            toggleSystemBar(false)
        }

        override fun onHideCustomView() {
            customWebViewCallback = null
            binding.customWebView.removeAllViews()
            binding.llView.visible()
            requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
            keepScreenOn(false)
            toggleSystemBar(true)
        }
    }

    inner class CustomWebViewClient : WebViewClient() {

        override fun shouldOverrideUrlLoading(
            view: WebView,
            request: WebResourceRequest
        ): Boolean {
            return shouldOverrideUrlLoading(request.url)
        }

        @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION", "KotlinRedundantDiagnosticSuppress")
        override fun shouldOverrideUrlLoading(view: WebView, url: String): Boolean {
            return shouldOverrideUrlLoading(Uri.parse(url))
        }

        /**
         * 如果有黑名单,黑名单匹配返回空白,
         * 没有黑名单再判断白名单,在白名单中的才通过,
         * 都没有不做处理
         */
        override fun shouldInterceptRequest(
            view: WebView,
            request: WebResourceRequest
        ): WebResourceResponse? {
            val url = request.url.toString()
            val source = viewModel.rssSource ?: return super.shouldInterceptRequest(view, request)
            val blacklist = source.contentBlacklist?.splitNotBlank(",")
            if (!blacklist.isNullOrEmpty()) {
                blacklist.forEach {
                    try {
                        if (url.startsWith(it) || url.matches(it.toRegex())) {
                            return createEmptyResource()
                        }
                    } catch (e: PatternSyntaxException) {
                        AppLog.put("黑名单规则正则语法错误 源名称:${source.sourceName} 正则:$it", e)
                    }
                }
            } else {
                val whitelist = source.contentWhitelist?.splitNotBlank(",")
                if (!whitelist.isNullOrEmpty()) {
                    whitelist.forEach {
                        try {
                            if (url.startsWith(it) || url.matches(it.toRegex())) {
                                return super.shouldInterceptRequest(view, request)
                            }
                        } catch (e: PatternSyntaxException) {
                            val msg = "白名单规则正则语法错误 源名称:${source.sourceName} 正则:$it"
                            AppLog.put(msg, e)
                        }
                    }
                    return createEmptyResource()
                }
            }
            return super.shouldInterceptRequest(view, request)
        }

        override fun onPageFinished(view: WebView, url: String) {
            super.onPageFinished(view, url)
            if (viewModel.document.value == null || view.url != url) return
            if (clearPreviousPage) {
                view.clearHistory()
                clearPreviousPage = false
            }
            view.title?.let { title ->
                if (WebPage.RSS.useTitle(title, url, view.url)) {
                    updateBrowserTitle(binding.titleBar, title)
                } else {
                    updateBrowserTitle(binding.titleBar, intent.getStringExtra("title"))
                }
            }
            viewModel.rssSource?.injectJs?.let {
                if (it.isNotBlank()) {
                    view.evaluateJavascript(it, null)
                }
            }
        }

        private fun createEmptyResource(): WebResourceResponse {
            return WebResourceResponse(
                "text/plain",
                "utf-8",
                ByteArrayInputStream("".toByteArray())
            )
        }

        private fun shouldOverrideUrlLoading(url: Uri): Boolean {
            val source = viewModel.rssSource
            val js = source?.shouldOverrideUrlLoading
            if (!js.isNullOrBlank()) {
                val t = SystemClock.uptimeMillis()
                val result = kotlin.runCatching {
                    runScriptWithContext(lifecycleScope.coroutineContext) {
                        source.evalJS(js) {
                            put("java", rssJsExtensions)
                            put("url", url.toString())
                        }.toString()
                    }
                }.onFailure {
                    AppLog.put("${source.getTag()}: url跳转拦截js出错", it)
                }.getOrNull()
                if (SystemClock.uptimeMillis() - t > 30) {
                    AppLog.put("${source.getTag()}: url跳转拦截js执行耗时过长")
                }
                if (result.isTrue()) {
                    return true
                }
            }
            when (WebPage.RSS.target(url.scheme)) {
                WebTarget.PAGE -> return false

                WebTarget.IMPORT -> {
                    startActivity<OnLineImportActivity> {
                        data = url
                    }
                    return true
                }

                WebTarget.CONFIRM -> {
                    binding.root.longSnackbar(R.string.jump_to_another_app, R.string.confirm) {
                        openUrl(url)
                    }
                    return true
                }
            }
        }

        override fun onReceivedSslError(
            view: WebView?,
            handler: SslErrorHandler?,
            error: SslError?
        ) {
            if (isFinishing || isDestroyed) {
                handler?.cancel()
                return
            }
            var handled = false
            alert("安全警告", "网站 SSL 证书验证失败（${error?.url.orEmpty()}），是否仍要继续访问？") {
                okButton {
                    handled = true
                    handler?.proceed()
                }
                cancelButton {
                    handled = true
                    handler?.cancel()
                }
                onDismiss {
                    if (!handled) {
                        handler?.cancel()
                    }
                }
            }
        }

    }

}
