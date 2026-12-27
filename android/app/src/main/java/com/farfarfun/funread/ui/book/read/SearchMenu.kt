package com.farfarfun.funread.ui.book.read

import com.farfarfun.funread.R
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.lib.theme.getPrimaryTextColor
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.book.searchContent.SearchResult
import com.farfarfun.funread.utils.ColorUtils
import io.flutter.plugin.common.MethodCall

class SearchMenu(private val host: ReadBookActivity) {
    internal var visible = false
        private set
    private var results = emptyList<SearchResult>()
    private var index = -1
    private var revision = 0
    private var open = false
    private var closing = false
    private var afterClose: (() -> Unit)? = null
    val bottomMenuVisible get() = visible && open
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
        if (visible) host.readerSurface?.updateSearch()
    }

    internal fun state() = mapOf(
        "revision" to revision, "closing" to closing, "open" to open,
        "count" to results.size, "chapter" to ReadBook.curTextChapter?.title.orEmpty()
    )

    fun runMenuIn() {
        if (bottomMenuVisible && !closing) return
        if (host.supportFragmentManager.isStateSaved) return
        revision++
        open = true
        closing = false
        afterClose = null
        visible = true
        host.upSystemUiVisibility()
        host.readerSurface?.updateControls()
    }

    internal fun hide() {
        revision++
        open = false
        closing = false
        visible = false
        afterClose = null
        host.readerSurface?.updateControls()
    }

    private fun close(done: (() -> Unit)? = null) {
        if (!bottomMenuVisible || closing) return
        revision++
        closing = true
        afterClose = done
        updateSearchInfo()
    }

    internal fun action(call: MethodCall) {
        if (!visible) return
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
                hide()
                host.showMenuBar()
            }
            "exit" -> close { host.exitSearchMenu() }
            "previous", "next" -> if (results.isNotEmpty() && !closing) {
                updateSearchResultIndex(index + if (call.method == "next") 1 else -1)
                selectedSearchResult?.let { host.navigateToSearch(it, index) }
            }
        }
    }

    internal val labels = mapOf("main" to R.string.main_menu, "content" to R.string.content,
        "size" to R.string.search_content_size, "previous" to R.string.go_to_top, "next" to R.string.go_to_bottom)

    internal fun settings() = with(host) {
        val bg = bottomBackground
        this@SearchMenu.state() + mapOf("background" to bg, "text" to getPrimaryTextColor(ColorUtils.isColorLight(bg)),
            "arrow" to drawableBytes(R.drawable.ic_arrow_right), "results" to drawableBytes(R.drawable.ic_toc),
            "main" to drawableBytes(R.drawable.ic_menu), "exit" to drawableBytes(R.drawable.ic_auto_page_stop),
            "previous" to drawableBytes(R.drawable.ic_arrow_drop_up),
            "next" to drawableBytes(R.drawable.ic_arrow_drop_down))
    }
}
