package com.farfarfun.funread.ui.book.manga

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Color
import androidx.core.content.ContextCompat
import androidx.core.content.res.use
import androidx.core.graphics.ColorUtils
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.api.MangaMotion
import com.farfarfun.funread.api.mangaFilter
import com.farfarfun.funread.api.mangaMatrix
import com.farfarfun.funread.api.mangaTap
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.api.Artwork
import kotlinx.coroutines.launch
import kotlinx.coroutines.ensureActive
import com.farfarfun.funread.help.http.ProgressManager
import com.farfarfun.funread.ui.book.manga.config.MangaColorFilterConfig
import com.farfarfun.funread.ui.book.manga.entities.BaseMangaPage
import com.farfarfun.funread.ui.book.manga.entities.MangaPage
import com.farfarfun.funread.ui.book.manga.entities.ReaderLoading
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.job
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.readerChannel
import com.farfarfun.funread.databinding.ActivityMangaBinding
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.ReadManga
import com.farfarfun.funread.ui.book.manga.config.MangaFooterConfig
import com.farfarfun.funread.ui.book.read.MangaMenu
import io.flutter.embedding.android.TransparencyMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.text.DateFormat
import java.util.Date
import com.google.android.material.R as materialR

class MangaStatus : ReaderPane("mangaStatus") {
    companion object {
        fun attach(host: ReadMangaActivity, binding: ActivityMangaBinding): MangaStatus {
            val manager = host.supportFragmentManager
            val id = binding.mangaMenu.id
            return manager.findFragmentById(id) as? MangaStatus ?: MangaStatus().also {
                manager.beginTransaction().add(id, it).commitNow()
            }
        }
    }

    override val restoreSystemBars = false
    override fun shouldAttachEngineToActivity() = false
    override fun getTransparencyMode() = TransparencyMode.transparent
    override val labels = mapOf("loading" to R.string.loading)
    var loading = true
        private set
    private var message: String? = null
    private var retry = false
    private var label = ""
    private var center = false
    private var hidden = true
    private var revision = 0
    private var nextId = 0
    private var owner: String? = null
    private var pages = linkedMapOf<Int, BaseMangaPage>()
    private var rows = emptyList<Map<String, Any>>()
    private var currentId = -1
    private var jump = 0
    private var filter = -1
    private var matrix = emptyList<Double>()
    private var horizontal = AppConfig.enableMangaHorizontalScroll
    private var disableScale = AppConfig.disableMangaScale
    private var disableClick = AppConfig.disableClickScroll
    private var prefetch = AppConfig.mangaPreDownloadNum
    private val preloaded = mutableMapOf<Int, Job>()
    private var movement: MangaMotion? = null
    private var tail = "loading"
    private var connected = false
    private val images = mutableMapOf<Int, Job>()
    private val host get() = requireActivity() as ReadMangaActivity
    private val menu get() = checkNotNull(host.findViewById<MangaMenu>(R.id.manga_menu))
    private var menuChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        menuChannel = requireContext().readerChannel(
            flutterEngine, lifecycleScope, "readerMenu",
            mapOf("previous" to R.string.previous_chapter, "next" to R.string.next_chapter),
            { menu.state() + menu.appearance() }
        ) { call ->
            when (call.method) {
                "opened" -> capturePickerBack(null)
                "closed" -> releasePickerBack()
                else -> menu.onReadAction(call.method, call.arguments as? Int)
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        menuChannel?.setMethodCallHandler(null)
        menuChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    internal fun refreshMenu() {
        if (connected && !loading) menuChannel?.invokeMethod("state", menu.state())
    }

    private val clock = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (!loading && !hidden) publish()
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
        "current" to currentId, "jump" to jump, "filter" to filter, "matrix" to matrix,
        "horizontal" to horizontal, "disableScale" to disableScale, "tail" to tail,
        "snap" to (movement?.snap == true), "mode" to (movement?.running?.ordinal ?: 0),
        "millis" to (movement?.millis ?: 0), "instant" to AppConfig.disableMangaPageAnim,
        "revision" to revision, "loading" to loading, "message" to message, "retry" to retry,
        "menu" to menu.showing, "label" to label, "center" to center, "hidden" to hidden,
        "clock" to DateFormat.getTimeInstance(DateFormat.SHORT).format(Date())
    )

    override fun settings(): Map<String, Any> {
        val context = requireContext()
        fun color(attr: Int, fallback: Int) = context.obtainStyledAttributes(intArrayOf(attr)).use {
            ColorUtils.setAlphaComponent(it.getColor(0, fallback), 200)
        }
        connected = true
        return mapOf(
            "rows" to rows, "paper" to context.getColor(R.color.book_ant_10),
            "background" to context.getColor(R.color.background), "ink" to AppConfig.isEInkMode,
            "foreground" to color(materialR.attr.colorOnSurface, Color.BLACK),
            "outline" to color(materialR.attr.colorSurface, Color.WHITE),
            "state" to snapshot()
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

    fun loaded(pos: Int) {
        currentId = pages.keys.elementAtOrNull(pos) ?: -1
        jump++
        loading = false
        message = null
        retry = false
        publish()
    }

    fun footer(config: MangaFooterConfig, text: String) {
        label = text
        center = config.footerOrientation == MangaFooterConfig.ALIGN_CENTER
        hidden = config.hideFooter
        if (!loading) publish()
    }

    private fun publish() {
        revision++
        if (connected) channel.invokeMethod("state", snapshot())
    }

    internal fun bind(config: MangaColorFilterConfig) {
        setColor(config)
        applyFilter()
    }

    internal fun submitList(list: List<BaseMangaPage>, done: Runnable) {
        val book = ReadManga.book?.bookUrl
        if (book != owner) {
            owner = book
            cancelImages()
            label = ""
        }
        val centered = current()
        val previous = java.util.IdentityHashMap<BaseMangaPage, Int>()
        pages.forEach { (id, item) -> previous[item] = id }
        pages = list.associateByTo(linkedMapOf()) { previous[it] ?: ++nextId }
        if (!loading && currentId !in pages) {
            currentId = pages.entries.firstOrNull { (_, page) ->
                centered != null && page.chapterIndex == centered.chapterIndex && page.index == centered.index
            }?.key ?: pages.keys.firstOrNull() ?: -1
            jump++
        }
        rows = pages.map { (id, item) ->
            when (item) {
                is ReaderLoading -> mapOf("id" to id, "message" to item.mMessage.orEmpty(), "volume" to item.isVolume)
                is MangaPage -> mapOf("id" to id, "last" to (item.index == item.imageCount - 1))
                else -> error("Unknown comic page")
            }
        }
        if (connected) channel.invokeMethod("rows", rows)
        done.run()
        if (!loading) preload(-1)
        publish()
    }

    internal fun current() = pages[currentId]

    internal fun seek(chapter: Int, page: Int): MangaPage? {
        val entry = pages.entries.firstOrNull { (_, item) ->
            item is MangaPage && item.chapterIndex == chapter && item.index == page
        } ?: return null
        val previous = currentId
        currentId = entry.key
        jump++
        publish()
        preload(previous)
        return entry.value as MangaPage
    }

    internal fun setColor(config: MangaColorFilterConfig) {
        matrix = with(config) { mangaMatrix(r, g, b, a).map { it.toDouble() } }
        publish()
    }

    internal fun applyFilter(value: Int = AppConfig.mangaEInkThreshold) {
        filter = mangaFilter(AppConfig.enableMangaEInk, AppConfig.enableMangaGray, value)
        publish()
    }

    internal fun motion(state: MangaMotion) {
        movement = state
        publish()
    }

    internal fun scrollPageTo(direction: Int) {
        if (connected && !loading) channel.invokeMethod("scroll", direction)
    }

    internal fun setPreloadCount(count: Int) {
        prefetch = count
        preload(-1)
    }
    internal fun setDisableClickScroll(disable: Boolean) { disableClick = disable }

    internal fun setHorizontalScroll(enable: Boolean) {
        horizontal = enable
        jump++
        publish()
    }

    internal fun setDisableMangaScale(disable: Boolean) {
        disableScale = disable
        publish()
    }

    internal fun startMore() {
        tail = "loading"
        publish()
    }

    internal fun moreFailed() {
        tail = "retry"
        publish()
    }

    internal fun more(hasNext: Boolean, loaded: Boolean) {
        tail = when {
            !hasNext -> "end"
            loaded -> "idle"
            else -> "loading"
        }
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

    private fun centered(id: Int) {
        val item = pages[id] ?: return
        if (loading || currentId == id) return
        val previous = currentId
        currentId = id
        host.pageChanged(item)
        preload(previous)
    }

    private fun preload(previous: Int) {
        val ids = pages.keys.toList()
        val indices = checkNotNull(NativeCore.mangaPreload(
            ids.indexOf(currentId), ids.indexOf(previous), ids.size, prefetch
        ))
        val upcoming = indices.map { ids[it] }.toSet()
        for (id in preloaded.keys - upcoming) preloaded.remove(id)?.cancel()
        val source = ReadManga.book?.origin
        for (id in upcoming) {
            val page = pages[id] as? MangaPage ?: continue
            preloaded.getOrPut(id) {
                lifecycleScope.launch {
                    try {
                        Artwork.bytes(page.mImageUrl, source, manga = true)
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
            "tap" -> if (!loading && !menu.showing) {
                val point = call.arguments as List<*>
                val density = resources.displayMetrics.density
                fun px(i: Int) = (point[i] as Number).toFloat() * density
                when (mangaTap(px(0), px(1), px(2).toInt(), px(3).toInt(), disableClick)) {
                    0 -> menu.runMenuIn()
                    1 -> scrollPageTo(-1)
                    2 -> scrollPageTo(1)
                }
            }
            "cancel" -> images.remove(call.arguments as Int)?.cancel()
            "image" -> {
                val id = requireNotNull(call.argument<Int>("id"))
                val token = requireNotNull(call.argument<Int>("token"))
                val page = pages[id] as? MangaPage ?: return null
                if (owner == null || owner != ReadManga.book?.bookUrl) return null
                val job = currentCoroutineContext().job
                images.put(token, job)?.cancel()
                val unsubscribe = ProgressManager.subscribe(page.mImageUrl) { _, percent, _, _ ->
                    if (connected && pages[id] === page && images[token] === job) {
                        channel.invokeMethod("progress", listOf(token, percent))
                    }
                }
                try {
                    val data = Artwork.bytes(page.mImageUrl, ReadManga.book?.origin, manga = true)
                    return data.takeIf { pages[id] === page && owner == ReadManga.book?.bookUrl && images[token] === job }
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
