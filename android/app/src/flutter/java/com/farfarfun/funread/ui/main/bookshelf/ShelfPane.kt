package com.farfarfun.funread.ui.main.bookshelf

import android.view.MotionEvent
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.BookCover
import kotlinx.coroutines.launch
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderTab
import com.farfarfun.funread.base.coverSettings
import io.flutter.plugin.common.MethodCall

class ShelfPane : ReaderTab("shelf") {
    private val host get() = requireParentFragment() as ShelfHost
    override val labels = mapOf("empty" to R.string.bookshelf_empty, "cover" to R.string.img_cover)
    override fun settings() = mapOf("shelf" to host.snapshot())
    override fun shouldAttachEngineToActivity() = true

    private fun coverState() = Triple(BookCover.defaultDrawable, AppConfig.useDefaultCover,
        BookCover.drawBookName to BookCover.drawBookAuthor)
    private var artwork = coverState()

    override fun onResume() {
        super.onResume()
        val current = coverState()
        if (artwork == current) return
        artwork = current
        viewLifecycleOwner.lifecycleScope.launch {
            val data = requireContext().coverSettings(128)
            if (artwork == current) channel.invokeMethod("artwork", data)
        }
    }

    override suspend fun handle(call: MethodCall): Any? = when (call.method) {
        "artwork" -> requireContext().coverSettings(128)
        "preview" -> host.preview(call)
        else -> host.action(call)
    }

    fun update(state: Map<String, Any>) {
        channel.invokeMethod("update", state)
        // Let the outer ViewPager take over at the first and last shelf tabs.
        val index = state["position"] as Int
        val count = state["count"] as Int
        var start = 0f
        view?.setOnTouchListener { view, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    start = event.x
                    if (count > 1) view.parent.requestDisallowInterceptTouchEvent(true)
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = event.x - start
                    if ((index == 0 && dx > 0) || (index == count - 1 && dx < 0)) {
                        view.parent.requestDisallowInterceptTouchEvent(false)
                    }
                }
            }
            false
        }
    }

    fun scrollToTop() = channel.invokeMethod("top", null)
}
