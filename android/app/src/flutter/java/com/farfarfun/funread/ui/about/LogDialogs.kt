package com.farfarfun.funread.ui.about

import android.os.Bundle
import android.text.SpannableString
import android.text.style.URLSpan
import android.text.util.Linkify
import android.view.View
import androidx.fragment.app.viewModels
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderListDialog
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.ui.widget.dialog.TextDialog
import com.farfarfun.funread.ui.widget.dialog.TextListDialog
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.LogUtils
import com.farfarfun.funread.utils.showDialogFragment
import io.flutter.plugin.common.MethodCall
import java.util.Date

class AppLogDialog : ReaderListDialog() {
    override fun panel() = LogPanel()
}

class CrashLogsDialog : ReaderListDialog() {
    override fun panel() = LogPanel()
}

class LogPanel : ReaderPane("logs") {
    private val host get() = requireParentFragment() as ReaderListDialog
    private val crash get() = host is CrashLogsDialog
    private val model by viewModels<CrashViewModel>()
    private var files = emptyList<FileDoc>()
    private var logs = emptyList<Triple<Long, String, Throwable?>>()
    private val links = mutableListOf<List<URLSpan>>()
    private var ready = false

    override fun shouldAttachEngineToActivity() = false
    override val labels get() = mapOf(
        "title" to if (crash) R.string.crash_log else R.string.log,
        "clear" to R.string.clear
    )
    override fun settings() = if (host is TextListDialog) {
        mapOf("listTitle" to host.arguments?.getString("title").orEmpty())
    } else mapOf("crash" to crash)

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        if (crash) {
            model.logLiveData.observe(viewLifecycleOwner) {
                files = it
                if (ready) channel.invokeMethod("rows", fileNames())
            }
            model.initData()
        }
    }

    private fun fileNames() = files.map { mapOf("message" to it.name) }

    private fun messageRow(message: String): Map<String, Any> {
        val text = SpannableString(message)
        Linkify.addLinks(text, Linkify.WEB_URLS)
        val spans = text.getSpans(0, text.length, URLSpan::class.java).sortedBy { text.getSpanStart(it) }
        links.add(spans)
        return mapOf(
            "message" to message,
            "links" to spans.map { listOf(text.getSpanStart(it), text.getSpanEnd(it)) }
        )
    }

    private fun appRows(): List<Map<String, Any>> {
        links.clear()
        if (host is TextListDialog) {
            return host.arguments?.getStringArrayList("values").orEmpty().map(::messageRow)
        }
        logs = AppLog.logs
        return logs.map { (time, message, error) ->
            messageRow(message) + mapOf("time" to LogUtils.logTimeFormat.format(Date(time)), "error" to (error != null))
        }
    }

    override suspend fun handle(call: MethodCall): Any? {
        if (host is TextListDialog && call.method !in listOf("ready", "link")) return null
        when (call.method) {
            "ready" -> {
                ready = true
                return if (crash) fileNames() else appRows()
            }
            "height" -> host.resize(call.arguments as Int)
            "clear" -> if (crash) {
                model.clearCrashLog()
            } else {
                AppLog.clear()
                logs = emptyList()
                links.clear()
                channel.invokeMethod("rows", emptyList<String>())
            }
            "link" -> {
                val row = requireNotNull(call.argument<Int>("row"))
                val link = requireNotNull(call.argument<Int>("link"))
                links.getOrNull(row)?.getOrNull(link)?.onClick(requireView())
            }
            "open" -> if (crash) {
                val file = files.find { it.name == call.arguments } ?: return null
                model.readFile(file) {
                    if (isAdded) host.showDialogFragment(TextDialog(file.name, it))
                }
            } else {
                logs.getOrNull(call.arguments as Int)?.third?.let {
                    host.showDialogFragment(TextDialog("Log", it.stackTraceToString()))
                }
            }
            else -> error("Unknown log action")
        }
        return null
    }
}
