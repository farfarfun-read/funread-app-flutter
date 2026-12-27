package com.farfarfun.funread.ui.book.manga

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import androidx.core.content.ContextCompat
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.api.Artwork
import kotlinx.coroutines.launch
import kotlinx.coroutines.ensureActive
import com.farfarfun.funread.help.http.ProgressManager
import com.farfarfun.funread.ui.book.manga.entities.MangaChapter
import com.farfarfun.funread.model.readingProgress
import java.text.DecimalFormat
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.job
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.ReadManga
import io.flutter.embedding.android.TransparencyMode
import io.flutter.plugin.common.MethodCall
import java.text.DateFormat
import java.util.Date

class MangaStatus : ReaderPane("mangaStatus") {
    companion object {
        fun attach(host: ReadMangaActivity): MangaStatus {
            val manager = host.supportFragmentManager
            val id = R.id.manga_menu
            return manager.findFragmentById(id) as? MangaStatus ?: MangaStatus().also {
                manager.beginTransaction().add(id, it).commitNow()
            }
        }
    }

    override val restoreSystemBars = false
    override fun shouldAttachEngineToActivity() = false
    override fun getTransparencyMode() = TransparencyMode.transparent
    override val labels = MangaMenu.labels + mapOf(
        "previous" to R.string.previous_chapter, "next" to R.string.next_chapter,
        "loading" to R.string.loading, "page" to R.string.manga_check_page_number,
        "chapter" to R.string.manga_check_chapter, "progress" to R.string.manga_check_progress
    )
    var loading = true
        private set
    private var message: String? = null
    private var retry = false
    private var footer: Map<String, Any>? = null
    private var revision = 0
    private var owner: String? = null
    private var chapters = emptyList<MangaChapter>()
    private val descriptors get() = chapters.map {
        mapOf("first" to it.first, "count" to it.imageCount, "kind" to it.kind, "title" to it.chapter.title)
    }
    private var footerConfig = AppConfig.mangaFooterConfig
    private val format = DecimalFormat("0.0%")
    private var currentId = -1
    private var jump = 0
    private var threshold = AppConfig.mangaEInkThreshold
    private var color = AppConfig.mangaColorFilter
    private var prefetch = AppConfig.mangaPreDownloadNum
    private val preloaded = mutableMapOf<Int, Job>()
    private var tail = "loading"
    private var connected = false
    private val images = mutableMapOf<Int, Job>()
    private val host get() = requireActivity() as ReadMangaActivity
    private val menu get() = host.mangaMenu

    private val clock = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (!loading && footer != null) publish()
        }
    }

    override fun onStart() {
        super.onStart()
        ContextCompat.registerReceiver(requireContext(), clock, IntentFilter(Intent.ACTION_TIME_TICK),
            ContextCompat.RECEIVER_EXPORTED)
        publish()
    }

    override fun onStop() {
        requireContext().unregisterReceiver(clock)
        super.onStop()
    }

    private fun snapshot() = mapOf(
        "current" to currentId, "jump" to jump, "threshold" to threshold, "color" to color,
        "tail" to tail, "flags" to host.controls.flags, "speed" to host.controls.speed, "visible" to host.resumed,
        "revision" to revision, "loading" to loading, "message" to message, "retry" to retry,
        "menu" to menu.showing, "footer" to footer,
        "controls" to if (menu.showing) menu.state() else null,
        "clock" to DateFormat.getTimeInstance(DateFormat.SHORT).format(Date())
    )

    override fun settings(): Map<String, Any> {
        val context = requireContext()
        connected = true
        return mapOf(
            "chapters" to descriptors, "paper" to context.getColor(R.color.book_ant_10),
            "background" to context.getColor(R.color.background), "ink" to AppConfig.isEInkMode,
            "state" to snapshot(), "menuStyle" to menu.appearance()
        )
    }

    fun showLoading() {
        loading = true
        message = null
        retry = false
        publish()
    }

    fun failed(text: String, canRetry: Boolean) {
        if (!loading) return
        message = text
        retry = canRetry
        publish()
    }

    internal fun configureFooter(saved: String) {
        footerConfig = saved
        updateFooter()
        publish()
    }

    private fun updateFooter() {
        val chapter = chapterAt(currentId) ?: return
        val page = currentId - chapter.images
        if (page !in 0 until chapter.imageCount) return
        val index = chapter.chapter.index
        footer = mapOf(
            "saved" to footerConfig, "name" to chapter.chapter.title,
            "ratio" to readingProgress(index, chapter.total, page, chapter.imageCount, format),
            "numbers" to intArrayOf(page, chapter.imageCount, index, chapter.total)
        )
    }

    private fun publish() {
        revision++
        if (connected) channel.invokeMethod("state", snapshot())
    }

    private fun chapterAt(id: Int) = chapters.firstOrNull { id in it }

    internal fun submit() {
        val book = ReadManga.book?.bookUrl
        if (book != owner) {
            owner = book
            cancelImages()
            footer = null
        }
        val centered = chapterAt(currentId)
        chapters = ReadManga.mangaChapters
        val current = ReadManga.curMangaChapter
        val start = ReadManga.mangaStart()
        if (loading && current != null) {
            currentId = start
            jump++
            loading = false
            message = null
            retry = false
            updateFooter()
            ReadManga.saveRead()
        } else if (!loading && chapterAt(currentId) == null) {
            val replacement = chapters.firstOrNull { it.chapter.index == centered?.chapter?.index }
            val restored = if (replacement != null && centered != null) {
                (replacement.images + (currentId - centered.images)).takeIf { it in replacement }
            } else null
            currentId = restored ?: chapters.firstOrNull()?.first ?: -1
            jump++
            updateFooter()
        }
        if (current != null) tail = when {
            !ReadManga.hasNextChapter -> "end"
            ReadManga.nextMangaChapter != null -> "idle"
            else -> "loading"
        }
        if (connected) channel.invokeMethod("chapters", descriptors)
        if (!loading) preload(-1)
        publish()
    }

    internal fun seek(page: Int) {
        val chapter = ReadManga.curMangaChapter ?: return
        if (page !in 0 until chapter.imageCount || chapter !in chapters) return
        centered(chapter.images + page, seek = true)
    }

    internal fun setColor(config: String) {
        color = config
        publish()
    }

    internal fun applyFilter(value: Int = AppConfig.mangaEInkThreshold) {
        threshold = value
        publish()
    }

    internal fun refresh(horizontalChanged: Boolean = false) {
        if (horizontalChanged) jump++
        publish()
    }

    internal fun scrollPageTo(direction: Int) {
        if (connected && !loading) channel.invokeMethod("scroll", direction)
    }

    internal fun setPreloadCount(count: Int) {
        prefetch = count
        preload(-1)
    }

    internal fun startMore() {
        tail = "loading"
        publish()
    }

    internal fun moreFailed() {
        tail = "retry"
        publish()
    }

    internal fun release() {
        connected = false
        cancelImages()
    }

    private fun cancelImages() {
        preloaded.values.forEach { it.cancel() }
        preloaded.clear()
        val pending = images.values.toList()
        images.clear()
        pending.forEach { it.cancel() }
    }

    override fun onDestroyView() {
        release()
        super.onDestroyView()
    }

    private fun centered(id: Int, seek: Boolean = false) {
        val chapter = chapterAt(id) ?: return
        if (loading || (!seek && currentId == id) || ReadManga.mCallback !== host) return
        val previous = currentId
        currentId = id
        if (!ReadManga.visiblePage(chapter, id)) {
            currentId = previous
            return
        }
        if (seek) jump++
        updateFooter()
        publish()
        preload(previous)
    }

    private fun preload(previous: Int) {
        val ranges = IntArray(chapters.size * 2)
        chapters.forEachIndexed { i, chapter ->
            ranges[i * 2] = chapter.first
            ranges[i * 2 + 1] = chapter.size
        }
        val upcoming = checkNotNull(NativeCore.mangaPreload(currentId, previous, ranges, prefetch)).toSet()
        for (id in preloaded.keys - upcoming) preloaded.remove(id)?.cancel()
        val source = ReadManga.book?.origin
        for (id in upcoming) {
            val url = chapterAt(id)?.image(id) ?: continue
            preloaded.getOrPut(id) {
                lifecycleScope.launch {
                    try {
                        Artwork.bytes(url, source, manga = true)
                    } catch (_: Exception) {
                        ensureActive()
                        // Foreground loads retry prefetch failures.
                    }
                }
            }
        }
    }

    override suspend fun handle(call: MethodCall): Any? {
        when (call.method) {
            "retry" -> if (retry && call.arguments == revision) {
                showLoading()
                ReadManga.loadOrUpContent()
            }
            "more" -> if (tail != "loading" && ReadManga.hasNextChapter) {
                startMore()
                ReadManga.loadOrUpContent()
            }
            "center" -> if (call.argument<Int>("jump") == jump) centered(requireNotNull(call.argument<Int>("id")))
            "opened" -> if (menu.showing) capturePickerBack(null)
            "closed" -> releasePickerBack()
            "back", "info", "dismiss", "previous", "next", "seekTo", "action", "hidden" ->
                menu.onReadAction(call.method, call.arguments)
            "menu" -> if (!loading && !menu.showing) menu.runMenuIn()
            "cancel" -> images.remove(call.arguments as Int)?.cancel()
            "image" -> {
                val id = requireNotNull(call.argument<Int>("id"))
                val token = requireNotNull(call.argument<Int>("token"))
                val chapter = chapterAt(id) ?: return null
                val url = chapter.image(id) ?: return null
                if (owner == null || owner != ReadManga.book?.bookUrl) return null
                val job = currentCoroutineContext().job
                images.put(token, job)?.cancel()
                val unsubscribe = ProgressManager.subscribe(url) { _, percent, _, _ ->
                    if (connected && chapterAt(id) === chapter && images[token] === job) {
                        channel.invokeMethod("progress", listOf(token, percent))
                    }
                }
                try {
                    val data = Artwork.bytes(url, ReadManga.book?.origin, manga = true)
                    return data.takeIf { chapterAt(id) === chapter && owner == ReadManga.book?.bookUrl && images[token] === job }
                } catch (e: CancellationException) {
                    if (images[token] === job) throw e
                    return null
                } finally {
                    unsubscribe()
                    if (images[token] === job) images.remove(token)
                }
            }
        }
        return null
    }
}
