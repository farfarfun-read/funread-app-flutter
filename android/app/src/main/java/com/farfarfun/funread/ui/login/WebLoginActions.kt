package com.farfarfun.funread.ui.login

import android.view.View
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.help.config.AppConfig
import io.flutter.plugin.common.MethodCall

internal fun WebViewLoginFragment.attachLoginActions() {
    binding.titleBar.toolbar.visibility = View.GONE
    binding.webLoginActions.visibility = View.VISIBLE
    if (childFragmentManager.findFragmentById(R.id.web_login_actions) == null) {
        childFragmentManager.beginTransaction().add(R.id.web_login_actions, WebLoginActions()).commitNow()
    }
}

class WebLoginActions : ReaderPane("webLogin") {
    private val host get() = requireParentFragment() as WebViewLoginFragment
    override val labels = emptyMap<String, Int>()
    override fun shouldAttachEngineToActivity() = false

    override fun settings() = mapOf(
        "title" to host.binding.titleBar.title.toString(),
        "ink" to AppConfig.isEInkMode,
        "check" to requireContext().drawableBytes(R.drawable.ic_check)
    )

    override suspend fun handle(call: MethodCall) {
        if (call.method == "confirm") host.confirmLogin()
    }
}
