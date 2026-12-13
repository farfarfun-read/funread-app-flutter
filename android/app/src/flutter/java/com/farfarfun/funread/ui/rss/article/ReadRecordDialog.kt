package com.farfarfun.funread.ui.rss.article

import android.os.Bundle
import android.text.SpannableString
import android.text.style.URLSpan
import android.text.util.Linkify
import android.view.View
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.lib.dialogs.alert
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.toastOnUi
import com.farfarfun.funread.utils.windowSize
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class ReadRecordDialog : BaseDialogFragment(R.layout.dialog_flutter_content) {
    private var height = 56

    override fun onStart() {
        super.onStart()
        resize(height)
    }

    private fun resize(dp: Int) {
        height = dp
        val decor = dialog?.window?.decorView ?: return
        val available = requireActivity().windowManager.windowSize.heightPixels
        setLayout(0.9f, (dp.dpToPx() + decor.paddingTop + decor.paddingBottom).coerceAtMost(available))
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (childFragmentManager.findFragmentById(R.id.dialog_flutter_content) == null) {
            childFragmentManager.beginTransaction().add(R.id.dialog_flutter_content, Panel()).commitNow()
        }
    }

    class Panel : ReaderPane("rssHistory") {
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf("title" to R.string.read_record, "clear" to R.string.clear)
        private val dao get() = appDb.rssReadRecordDao
        private var links = emptyList<List<URLSpan>>()

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "rows" -> {
                    val urls = mutableListOf<List<URLSpan>>()
                    val rows = withContext(IO) {
                        dao.getRecords().map { row ->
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
                    val spans = links[requireNotNull(call.argument<Int>("index"))]
                    spans[requireNotNull(call.argument<Int>("link"))].onClick(requireView())
                }
                "clear" -> {
                    val count = withContext(IO) { dao.countRecords }
                    alert(R.string.draw) {
                        setMessage(getString(R.string.sure_del) + "\n$count " + getString(R.string.read_record))
                        noButton()
                        yesButton {
                            lifecycleScope.launch {
                                try {
                                    withContext(IO) { dao.deleteAllRecord() }
                                    links = emptyList()
                                    channel.invokeMethod("cleared", null)
                                } catch (e: android.database.SQLException) {
                                    context?.toastOnUi(e.localizedMessage ?: getString(R.string.error))
                                }
                            }
                        }
                    }
                }
                else -> error("Unknown RSS history action")
            }
            return null
        }
    }
}
