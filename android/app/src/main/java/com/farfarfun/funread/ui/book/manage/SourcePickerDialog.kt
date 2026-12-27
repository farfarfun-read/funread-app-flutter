package com.farfarfun.funread.ui.book.manage

import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.ui.widget.number.NumberPickerDialog
import com.farfarfun.funread.utils.setLayout
import io.flutter.embedding.android.RenderMode
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class SourcePickerDialog : BaseDialogFragment(R.layout.dialog_flutter_content) {
    override fun onStart() {
        super.onStart()
        setLayout(1f, ViewGroup.LayoutParams.MATCH_PARENT)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (childFragmentManager.findFragmentById(R.id.dialog_flutter_content) == null) {
            childFragmentManager.beginTransaction().add(R.id.dialog_flutter_content, Panel()).commitNow()
        }
    }

    interface Callback {
        fun sourceOnClick(sourceUrl: String)
    }

    class Panel : ReaderPane("sourcePicker") {
        override fun getRenderMode() = RenderMode.surface
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf(
            "clear" to R.string.clear, "delay" to R.string.change_source_delay,
            "overflow" to androidx.appcompat.R.string.abc_action_menu_overflow_description
        )
        override fun settings() = mapOf("hint" to getString(R.string.search_book_source))

        private var watching = false
        override suspend fun handle(call: MethodCall) {
            when (call.method) {
                "ready" -> if (!watching) {
                    watching = true
                    lifecycleScope.launch {
                        appDb.observe("book_sources") {
                            mapOf("store" to appDb.readHandle(), "revision" to appDb.revision("book_sources"))
                        }.collect { channel.invokeMethod("update", it) }
                    }
                }
                "delay" -> NumberPickerDialog(requireContext())
                    .setTitle(getString(R.string.change_source_delay))
                    .setMaxValue(9999)
                    .setMinValue(0)
                    .setValue(AppConfig.batchChangeSourceDelay)
                    .show {
                        AppConfig.batchChangeSourceDelay = it
                    }
                "choose" -> {
                    val key = requireNotNull(call.argument<String>("key"))
                    val revision = call.argument<Number>("revision")?.toLong()
                    val available = withContext(IO) {
                        synchronized(appDb) {
                            appDb.revision("book_sources") == revision &&
                                appDb.bookSourceDao.getBookSourcePart(key)?.enabled == true
                        }
                    }
                    if (!available || !isAdded || revision != appDb.revision("book_sources")) return
                    val dialog = requireParentFragment() as SourcePickerDialog
                    ((dialog.parentFragment as? Callback) ?: activity as? Callback)?.sourceOnClick(key)
                    dialog.dismissAllowingStateLoss()
                }
                else -> error("Unknown source picker action")
            }
        }
    }
}
