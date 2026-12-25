package com.farfarfun.funread.ui.book.manga.recyclerview

import androidx.recyclerview.widget.RecyclerView
import com.farfarfun.funread.api.MangaAuto
import com.farfarfun.funread.api.MangaMotion
import androidx.recyclerview.widget.RecyclerView.SCROLL_STATE_IDLE
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

class ScrollTimer(
    private val callback: ScrollCallback,
    private val recyclerView: RecyclerView,
    private val coroutineScope: CoroutineScope,
) : RecyclerView.OnScrollListener() {
    private var running = MangaAuto.Off
    private var millis = 0
    private var pages: Job? = null

    internal fun applyMotion(state: MangaMotion) {
        if (running == state.running && millis == state.millis) return
        pages?.cancel()
        pages = null
        if (running == MangaAuto.Scroll) {
            recyclerView.removeOnScrollListener(this)
            recyclerView.stopScroll()
        }
        running = state.running
        millis = state.millis
        when (running) {
            MangaAuto.Off -> Unit
            MangaAuto.Scroll -> {
                recyclerView.addOnScrollListener(this)
                callback.scrollBy(millis)
            }
            MangaAuto.Page -> pages = coroutineScope.launch {
                while (isActive) {
                    delay(millis.toLong())
                    callback.scrollPage()
                }
            }
        }
    }

    override fun onScrollStateChanged(recyclerView: RecyclerView, newState: Int) {
        if (running == MangaAuto.Scroll && newState == SCROLL_STATE_IDLE) callback.scrollBy(millis)
    }

    interface ScrollCallback {
        fun scrollBy(millis: Int)
        fun scrollPage()
    }
}