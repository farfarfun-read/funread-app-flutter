package com.farfarfun.funread.ui.login

import android.annotation.SuppressLint
import android.graphics.Bitmap
import android.net.Uri
import android.net.http.SslError
import android.os.Bundle
import android.view.LayoutInflater
import android.view.ViewGroup
import com.farfarfun.funread.ui.browser.withBrowserActions
import android.view.View
import android.webkit.CookieManager
import android.webkit.SslErrorHandler
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.fragment.app.activityViewModels
import com.farfarfun.funread.R
import androidx.fragment.app.Fragment
import com.farfarfun.funread.ui.browser.BrowserActions
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.data.entities.BaseSource
import com.farfarfun.funread.help.http.CookieStore
import com.farfarfun.funread.base.confirmCertificate
import com.farfarfun.funread.utils.NetworkUtils
import com.farfarfun.funread.utils.WebPage
import com.farfarfun.funread.utils.WebTarget
import com.farfarfun.funread.utils.openUrl

class WebViewLoginFragment : Fragment() {
    override fun onCreateView(inflater: LayoutInflater, container: ViewGroup?, savedInstanceState: Bundle?) =
        WebView(requireContext()).withBrowserActions()

    private val loginPage get() = checkNotNull(requireView().findViewById<WebView>(R.id.web_view))
    private val viewModel by activityViewModels<SourceLoginViewModel>()

    private var checking = false

    private lateinit var actions: BrowserActions

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        viewModel.source?.let {
            actions = BrowserActions.attach(childFragmentManager, getString(R.string.login_source, it.getTag()))
            initWebView(it)
        }
    }

    internal fun confirmLogin() {
        if (checking) return
        checking = true
        actions.notice(getString(R.string.check_host_cookie))
        viewModel.source?.let(::loadUrl)
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun initWebView(source: BaseSource) {
        loginPage.settings.apply {
            mixedContentMode = WebSettings.MIXED_CONTENT_ALWAYS_ALLOW
            domStorageEnabled = true
            allowFileAccess = false
            useWideViewPort = true
            loadWithOverviewMode = true
            builtInZoomControls = true
            javaScriptEnabled = true
            displayZoomControls = false
            viewModel.headerMap[AppConst.UA_NAME]?.let {
                userAgentString = it
            }
        }
        val cookieManager = CookieManager.getInstance()
        loginPage.webViewClient = object : WebViewClient() {
            override fun onPageStarted(view: WebView?, url: String?, favicon: Bitmap?) {
                val cookie = cookieManager.getCookie(url)
                CookieStore.setCookie(source.getKey(), cookie)
                super.onPageStarted(view, url, favicon)
            }

            override fun onPageFinished(view: WebView?, url: String?) {
                val cookie = cookieManager.getCookie(url)
                CookieStore.setCookie(source.getKey(), cookie)
                if (checking) {
                    activity?.finish()
                }
                super.onPageFinished(view, url)
            }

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

            private fun shouldOverrideUrlLoading(url: Uri): Boolean {
                when (WebPage.LOGIN.target(url.scheme)) {
                    WebTarget.PAGE -> return false

                    else -> {
                        actions.notice(getString(R.string.jump_to_another_app), getString(R.string.confirm)) {
                            context?.openUrl(url)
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
                activity.confirmCertificate(view, handler, error, login = true)
            }
        }
        loginPage.webChromeClient = object : WebChromeClient() {

            override fun onProgressChanged(view: WebView?, newProgress: Int) {
                super.onProgressChanged(view, newProgress)
                actions.progress(newProgress)
            }

        }
        loadUrl(source)
    }

    private fun loadUrl(source: BaseSource) {
        val loginUrl = source.loginUrl ?: return
        val absoluteUrl = NetworkUtils.getAbsoluteURL(source.getKey(), loginUrl)
        loginPage.loadUrl(absoluteUrl, viewModel.headerMap)
    }

    override fun onDestroyView() {
        loginPage.destroy()
        super.onDestroyView()
    }

}
