package com.farfarfun.funread.ui.book.source.debug

import android.text.SpannableString
import android.text.style.URLSpan
import android.text.util.Linkify
import androidx.lifecycle.ViewModel
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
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
    protected var choices = emptyList<List<String>>()
        set(value) {
            field = value
            output?.send("choices", value)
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
            if (state == -1 || state == 1000) stopLoading()
        }
    }

    protected fun stopLoading() {
        loading = false
        output?.send("loading", false)
    }

    protected abstract val actions: Map<String, Int>
    protected abstract fun action(name: String)
    protected open fun search(key: String) = Unit

    class Output : ReaderPane("sourceDebug") {
        private val host get() = requireActivity() as SourceDebugActivity<*>
        private var ready = false
        override fun shouldAttachEngineToActivity() = true
        override val labels = mapOf(
            "title" to R.string.debug_source, "clear" to R.string.clear, "search" to R.string.search,
            "scan" to R.string.scan_qr_code, "more" to androidx.appcompat.R.string.abc_action_menu_overflow_description
        )
        override fun settings() = with(requireContext()) {
            mapOf(
                "button" to getColor(R.color.btn_bg_press), "press" to getColor(R.color.btn_bg_press_2),
                "book" to (host is BookSourceDebugActivity), "hint" to getString(R.string.search_book_key),
                "scanIcon" to drawableBytes(R.drawable.ic_scan),
                "actions" to host.actions.mapValues { getString(it.value) }
            )
        }

        fun send(method: String, value: Any?) {
            if (ready) channel.invokeMethod(method, value)
        }

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "ready" -> {
                    ready = true
                    return mapOf("logs" to host.logs, "loading" to host.loading, "help" to host.help,
                        "keyword" to host.keyword, "choices" to host.choices)
                }
                "back" -> host.finish()
                "action" -> host.action(call.arguments as String)
                "search" -> (call.arguments as? String)?.takeIf { it.isNotBlank() }?.let(host::search)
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
