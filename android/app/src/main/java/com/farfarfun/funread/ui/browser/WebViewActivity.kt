package com.farfarfun.funread.ui.browser

import android.annotation.SuppressLint
import android.content.pm.ActivityInfo
import android.net.Uri
import android.net.http.SslError
import android.os.Bundle
import android.view.View
import android.webkit.CookieManager
import android.webkit.SslErrorHandler
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.activity.addCallback
import androidx.activity.viewModels
import androidx.core.view.size
import com.farfarfun.funread.R
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.constant.AppConst.imagePathKey
import com.farfarfun.funread.databinding.ActivityWebViewBinding
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.http.CookieStore
import com.farfarfun.funread.lib.dialogs.SelectItem
import com.farfarfun.funread.base.confirmCertificate
import com.farfarfun.funread.base.confirmRemoval
import com.farfarfun.funread.base.webImageActions
import com.farfarfun.funread.lib.theme.accentColor
import com.farfarfun.funread.model.Download
import com.farfarfun.funread.ui.association.OnLineImportActivity
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.utils.ACache
import com.farfarfun.funread.utils.gone
import com.farfarfun.funread.utils.invisible
import com.farfarfun.funread.utils.keepScreenOn
import com.farfarfun.funread.utils.WebPage
import com.farfarfun.funread.utils.WebTarget
import com.farfarfun.funread.utils.longSnackbar
import com.farfarfun.funread.utils.openUrl
import com.farfarfun.funread.utils.sendToClip
import com.farfarfun.funread.utils.setDarkeningAllowed
import com.farfarfun.funread.utils.startActivity
import com.farfarfun.funread.utils.toggleSystemBar
import com.farfarfun.funread.utils.handleWebBack
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import com.farfarfun.funread.utils.visible
import com.farfarfun.funread.help.http.CookieManager as AppCookieManager

class WebViewActivity : VMBaseActivity<ActivityWebViewBinding, WebViewModel>() {

    override val binding by viewBinding(ActivityWebViewBinding::inflate)
    override val viewModel by viewModels<WebViewModel>()
    private var customWebViewCallback: WebChromeClient.CustomViewCallback? = null
    private var webPic: String? = null
    private var isCloudflareChallenge = false
    private var isFullScreen = false
    private val saveImage = registerForActivityResult(HandleFileContract()) {
        it.uri?.let { uri ->
            ACache.get().put(imagePathKey, uri.toString())
            viewModel.saveImage(webPic, uri.toString())
        }
    }

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        attachBrowserActions(binding.titleBar, intent.getStringExtra("title") ?: getString(R.string.loading))
        viewModel.initData(intent) { page ->
            val url = page.url
            val headerMap = page.headers
            initWebView(url, headerMap)
            val html = page.html
            if (html.isNullOrEmpty()) {
                binding.webView.loadUrl(url, headerMap)
            } else {
                binding.webView.loadDataWithBaseURL(url, html, "text/html", "utf-8", url)
            }
        }
        onBackPressedDispatcher.addCallback(this) {
            val handled = binding.webView.handleWebBack(
                binding.customWebView.size > 0, customWebViewCallback,
                if (isFullScreen) ::toggleFullScreen else null
            )
            if (!handled) finish()
        }
    }

    override fun openOptionsMenu() {
        val actions = linkedMapOf<Int, () -> Unit>(
            R.string.open_in_browser to { openUrl(viewModel.baseUrl) },
            R.string.copy_url to { sendToClip(viewModel.baseUrl) },
            R.string.full_screen to ::toggleFullScreen
        )
        if (viewModel.sourceOrigin.isNotEmpty()) {
            actions[R.string.disable_source] = {
                viewModel.changeSource(delete = false) { finish() }
            }
            actions[R.string.delete_source] = {
                confirmRemoval(viewModel.sourceName) {
                    viewModel.changeSource(delete = true) { finish() }
                }
            }
        }
        showBrowserMenu(actions)
    }

    internal fun confirmBrowser() {
        if (viewModel.sourceVerificationEnable) {
            viewModel.saveVerificationResult(binding.webView) { finish() }
        } else {
            finish()
        }
    }

    //实现starBrowser调起页面全屏
    private fun toggleFullScreen() {
        isFullScreen = !isFullScreen

        toggleSystemBar(!isFullScreen)

        if (isFullScreen) {
            supportActionBar?.hide()
        } else {
            supportActionBar?.show()
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun initWebView(url: String, headerMap: HashMap<String, String>) {
        binding.progressBar.fontColor = accentColor
        binding.webView.webChromeClient = CustomWebChromeClient()
        binding.webView.webViewClient = CustomWebViewClient()
        binding.webView.settings.apply {
            setDarkeningAllowed(AppConfig.isNightTheme)
            mixedContentMode = WebSettings.MIXED_CONTENT_ALWAYS_ALLOW
            domStorageEnabled = true
            allowFileAccess = false
            allowContentAccess = true
            useWideViewPort = true
            loadWithOverviewMode = true
            javaScriptEnabled = true
            builtInZoomControls = true
            displayZoomControls = false
            headerMap[AppConst.UA_NAME]?.let {
                userAgentString = it
            }
        }
        AppCookieManager.applyToWebView(url)
        binding.webView.setOnLongClickListener {
            val hitTestResult = binding.webView.hitTestResult
            if (hitTestResult.type == WebView.HitTestResult.IMAGE_TYPE ||
                hitTestResult.type == WebView.HitTestResult.SRC_IMAGE_ANCHOR_TYPE
            ) {
                hitTestResult.extra?.let { webPic ->
                    webImageActions({ saveImage(webPic) }, { selectSaveFolder() })
                    return@setOnLongClickListener true
                }
            }
            return@setOnLongClickListener false
        }
        binding.webView.setDownloadListener { downloadUrl, _, contentDisposition, _, _ ->
            val fileName = Download.guessFileName(this, downloadUrl, contentDisposition)
                ?: return@setDownloadListener
            binding.llView.longSnackbar(fileName, getString(R.string.action_download)) {
                Download.start(this, downloadUrl, fileName)
            }
        }
    }

    private fun saveImage(webPic: String) {
        this.webPic = webPic
        val path = ACache.get().getAsString(imagePathKey)
        if (path.isNullOrEmpty()) {
            selectSaveFolder()
        } else {
            viewModel.saveImage(webPic, path)
        }
    }

    private fun selectSaveFolder() {
        val default = arrayListOf<SelectItem<Int>>()
        val path = ACache.get().getAsString(imagePathKey)
        if (!path.isNullOrEmpty()) {
            default.add(SelectItem(path, -1))
        }
        saveImage.launch {
            otherActions = default
        }
    }

    override fun finish() {
        viewModel.close()
        super.finish()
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
            binding.customWebView.removeAllViews()
            binding.llView.visible()
            requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
            keepScreenOn(false)
            toggleSystemBar(true)
        }
    }

    inner class CustomWebViewClient : WebViewClient() {
        override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean =
            shouldOverrideUrlLoading(request.url)

        override fun onPageFinished(view: WebView?, url: String?) {
            super.onPageFinished(view, url)
            val cookieManager = CookieManager.getInstance()
            url?.let {
                CookieStore.setCookie(it, cookieManager.getCookie(it))
            }
            view?.title?.let { title ->
                if (WebPage.BROWSER.useTitle(title, url, view.url)) {
                    updateBrowserTitle(title)
                } else {
                    updateBrowserTitle(intent.getStringExtra("title"))
                }
                view.evaluateJavascript("!!window._cf_chl_opt") {
                    if (it == "true") {
                        isCloudflareChallenge = true
                    } else if (isCloudflareChallenge && viewModel.sourceVerificationEnable) {
                        viewModel.saveVerificationResult(binding.webView) {
                            finish()
                        }
                    }
                }
            }
        }

        private fun shouldOverrideUrlLoading(url: Uri): Boolean {
            when (WebPage.BROWSER.target(url.scheme)) {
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
            confirmCertificate(view, handler, error)
        }

    }

}
