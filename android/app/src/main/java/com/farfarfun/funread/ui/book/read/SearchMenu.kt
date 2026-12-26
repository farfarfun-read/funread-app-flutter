package com.farfarfun.funread.ui.book.read

import android.content.Context
import android.util.AttributeSet
import android.view.MotionEvent
import android.widget.FrameLayout
import androidx.core.view.isVisible
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.lib.theme.getPrimaryTextColor
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.book.searchContent.SearchResult
import com.farfarfun.funread.utils.ColorUtils
import com.farfarfun.funread.utils.activity
import io.flutter.embedding.android.TransparencyMode
import io.flutter.plugin.common.MethodCall
import kotlin.math.abs
import kotlin.math.min

class SearchMenu(context: Context, attrs: AttributeSet) : FrameLayout(context, attrs) {
    private val host get() = activity as CallBack
    private val manager get() = activity?.supportFragmentManager
    private val panel get() = manager?.findFragmentById(id) as? Panel
    private var results = emptyList<SearchResult>()
    private var index = -1
    private var revision = 0
    private var open = false
    private var closing = false
    private var afterClose: (() -> Unit)? = null
    val bottomMenuVisible get() = isVisible && open
    val selectedSearchResult get() = results.getOrNull(index)
    var previousSearchResult: SearchResult? = null
        private set

    fun upSearchResultList(resultList: List<SearchResult>) {
        results = resultList.toList()
        index = -1
        previousSearchResult = null
        updateSearchInfo()
    }

    fun updateSearchResultIndex(updateIndex: Int) {
        previousSearchResult = selectedSearchResult
        index = NativeCore.searchResultIndex(updateIndex, results.size)
    }

    fun updateSearchInfo() {
        if (isVisible) panel?.refresh()
    }

    private fun state() = mapOf(
        "revision" to revision, "closing" to closing, "open" to open,
        "count" to results.size, "chapter" to ReadBook.curTextChapter?.title.orEmpty()
    )

    fun runMenuIn() {
        if (bottomMenuVisible && !closing) return
        val fragments = manager ?: return
        if (fragments.isStateSaved) return
        revision++
        open = true
        closing = false
        afterClose = null
        isVisible = true
        host.upSystemUiVisibility()
        if (panel == null) fragments.beginTransaction().add(id, Panel()).commitNow()
        else updateSearchInfo()
    }

    private fun close(done: (() -> Unit)? = null) {
        if (!bottomMenuVisible || closing) return
        revision++
        closing = true
        afterClose = done
        updateSearchInfo()
    }

    // Keep page gestures outside the two Flutter buttons when the bottom bar is hidden.
    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        if (!open && event.actionMasked == MotionEvent.ACTION_DOWN) {
            val scale = resources.displayMetrics.density
            val edge = min(event.x, width - event.x) / scale
            if (results.isEmpty() || edge !in 16f..56f || abs(event.y - height / 2f) > 20 * scale) return false
        }
        return super.dispatchTouchEvent(event)
    }

    private fun action(call: MethodCall) {
        if (!isVisible) return
        when (call.method) {
            "shown" -> if (call.arguments == revision && open && !closing) host.upSystemUiVisibility()
            "hidden" -> if (call.arguments == revision && closing) {
                open = false
                closing = false
                val done = afterClose
                afterClose = null
                updateSearchInfo()
                done?.invoke()
                host.upSystemUiVisibility()
            }
            "dismiss" -> close()
            "results" -> close { host.openSearchActivity(selectedSearchResult?.query) }
            "main" -> close {
                host.cancelSelect()
                isVisible = false
                host.showMenuBar()
            }
            "exit" -> close { host.exitSearchMenu() }
            "previous", "next" -> if (results.isNotEmpty() && !closing) {
                updateSearchResultIndex(index + if (call.method == "next") 1 else -1)
                selectedSearchResult?.let { host.navigateToSearch(it, index) }
            }
        }
    }

    class Panel : ReaderPane("readerSearch") {
        private val menu get() = checkNotNull(requireActivity().findViewById<SearchMenu>(R.id.search_menu))
        override val restoreSystemBars = false
        override fun shouldAttachEngineToActivity() = false
        override fun getTransparencyMode() = TransparencyMode.transparent
        override val labels = mapOf("main" to R.string.main_menu, "content" to R.string.content,
            "size" to R.string.search_content_size, "previous" to R.string.go_to_top, "next" to R.string.go_to_bottom)

        override fun settings() = with(requireContext()) {
            val bg = bottomBackground
            menu.state() + mapOf("background" to bg, "text" to getPrimaryTextColor(ColorUtils.isColorLight(bg)),
                "arrow" to drawableBytes(R.drawable.ic_arrow_right), "results" to drawableBytes(R.drawable.ic_toc),
                "main" to drawableBytes(R.drawable.ic_menu), "exit" to drawableBytes(R.drawable.ic_auto_page_stop),
                "previous" to drawableBytes(R.drawable.ic_arrow_drop_up),
                "next" to drawableBytes(R.drawable.ic_arrow_drop_down))
        }

        fun refresh() {
            if (view != null) channel.invokeMethod("state", menu.state())
        }

        override suspend fun handle(call: MethodCall) = menu.action(call)
    }

    interface CallBack {
        var isShowingSearchResult: Boolean
        fun openSearchActivity(searchWord: String?)
        fun showSearchSetting()
        fun upSystemUiVisibility()
        fun exitSearchMenu()
        fun showMenuBar()
        fun navigateToSearch(searchResult: SearchResult, index: Int)
        fun onMenuShow()
        fun onMenuHide()
        fun cancelSelect()
    }

}
