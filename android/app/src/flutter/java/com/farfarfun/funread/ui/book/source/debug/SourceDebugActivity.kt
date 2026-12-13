package com.farfarfun.funread.ui.book.source.debug

import android.text.SpannableString
import android.text.style.URLSpan
import android.text.util.Linkify
import androidx.lifecycle.ViewModel
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.databinding.FlutterSourceDebugBinding
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.launch

abstract class SourceDebugActivity<VM : ViewModel> : VMBaseActivity<FlutterSourceDebugBinding, VM>() {
    override val binding by viewBinding(FlutterSourceDebugBinding::inflate)
    private val output get() = supportFragmentManager.findFragmentById(R.id.debug_body) as? Output
    private val logs = mutableListOf<Map<String, Any>>()
    private var loading = false
    protected var help = false
        set(value) {
            field = value
            output?.send("help", value)
        }
    protected var keyword = "我的"
        set(value) {
            field = value
            output?.send("keyword", value)
        }
    protected var explore = "系统::http://xxx"
        set(value) {
            field = value
            output?.send("explore", value)
        }

    protected fun initOutput() {
        if (output == null) {
            supportFragmentManager.beginTransaction().add(R.id.debug_body, Output()).commitNow()
        }
    }

    protected fun clearLogs() {
        logs.clear()
        output?.send("clear", null)
    }

    protected fun startLoading() {
        loading = true
        output?.send("loading", true)
    }

    protected fun printLog(state: Int, msg: String) {
        lifecycleScope.launch {
            val text = SpannableString(msg)
            Linkify.addLinks(text, Linkify.WEB_URLS)
            val links = text.getSpans(0, text.length, URLSpan::class.java).sortedBy { text.getSpanStart(it) }
            val entry = mapOf("text" to msg, "links" to links.map {
                listOf(text.getSpanStart(it), text.getSpanEnd(it), it.url)
            })
            logs.add(entry)
            output?.send("append", entry)
            if (state == -1 || state == 1000) {
                loading = false
                output?.send("loading", false)
            }
        }
    }

    protected open fun shortcut(name: String) = Unit

    class Output : ReaderPane("sourceDebug") {
        private val host get() = requireActivity() as SourceDebugActivity<*>
        private var ready = false
        override val labels = emptyMap<String, Int>()
        override fun settings() = mapOf(
            "button" to requireContext().getColor(R.color.btn_bg_press),
            "press" to requireContext().getColor(R.color.btn_bg_press_2)
        )

        fun send(method: String, value: Any?) {
            if (ready) channel.invokeMethod(method, value)
        }

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "ready" -> {
                    ready = true
                    return mapOf("logs" to host.logs, "loading" to host.loading, "help" to host.help,
                        "keyword" to host.keyword, "explore" to host.explore)
                }
                "shortcut" -> host.shortcut(call.arguments as String)
                "link" -> {
                    val url = call.arguments as String
                    if (url.startsWith("http://", true) || url.startsWith("https://", true) ||
                        url.startsWith("rtsp://", true)) URLSpan(url).onClick(requireView())
                }
                else -> error("Unknown debug action")
            }
            return null
        }
    }
}
