package com.farfarfun.funread.ui.rss.article

import android.text.SpannableString
import android.text.style.URLSpan
import android.text.util.Linkify
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderListDialog
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.api.RssHistoryApi
import com.farfarfun.funread.base.ConfirmationDialog
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.toastOnUi
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class ReadRecordDialog : ReaderListDialog() {
    override fun panel() = Panel()

    class Panel : ReaderPane("rssHistory") {
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf("title" to R.string.read_record, "clear" to R.string.clear)
        private var links = emptyList<List<URLSpan>>()

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "rows" -> {
                    val urls = mutableListOf<List<URLSpan>>()
                    val rows = withContext(IO) {
                        RssHistoryApi.rows().map { row ->
                            val text = SpannableString(row.record)
                            Linkify.addLinks(text, Linkify.WEB_URLS)
                            val spans = text.getSpans(0, text.length, URLSpan::class.java)
                                .sortedBy { text.getSpanStart(it) }
                            urls.add(spans)
                            mapOf("title" to row.title.orEmpty(), "record" to row.record,
                                "links" to spans.map { listOf(text.getSpanStart(it), text.getSpanEnd(it)) })
                        }
                    }
                    links = urls
                    return rows
                }
                "height" -> (requireParentFragment() as ReadRecordDialog).resize(call.arguments as Int)
                "open" -> {
                    val spans = links.getOrNull(requireNotNull(call.argument<Int>("index"))) ?: return null
                    spans.getOrNull(requireNotNull(call.argument<Int>("link")))?.onClick(requireView())
                }
                "clear" -> {
                    val count = withContext(IO) { RssHistoryApi.count() }
                    showDialogFragment<ConfirmClear> { putInt("count", count) }
                }
                else -> error("Unknown RSS history action")
            }
            return null
        }

        fun clearConfirmed() {
            viewLifecycleOwner.lifecycleScope.launch {
                try {
                    withContext(IO) { RssHistoryApi.clear() }
                    links = emptyList()
                    channel.invokeMethod("cleared", null)
                } catch (e: android.database.SQLException) {
                    activity?.toastOnUi(e.localizedMessage ?: getString(R.string.error))
                }
            }
        }
    }

    class ConfirmClear : ConfirmationDialog() {
        override val title = R.string.draw
        override val message get() = getString(R.string.sure_del) + "\n" +
            requireArguments().getInt("count") + " " + getString(R.string.read_record)

        override fun answer(yes: Boolean) {
            if (yes) (requireParentFragment() as ReadRecordDialog.Panel).clearConfirmed()
        }
    }
}
