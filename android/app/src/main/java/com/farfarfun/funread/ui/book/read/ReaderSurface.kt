package com.farfarfun.funread.ui.book.read

import android.annotation.SuppressLint
import android.graphics.Paint
import android.graphics.drawable.BitmapDrawable
import android.view.TextureView
import android.view.ViewGroup
import androidx.core.view.descendants
import android.view.ViewTreeObserver
import android.graphics.Bitmap
import java.io.ByteArrayOutputStream
import java.util.IdentityHashMap
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.text.TextPaint
import android.view.View
import com.farfarfun.funread.constant.PageAnim
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.help.book.isImage
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.help.config.ThemeConfig
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.book.read.page.TurnPage
import com.farfarfun.funread.ui.book.read.page.PageView
import com.farfarfun.funread.ui.book.read.page.entities.TextPos
import com.farfarfun.funread.ui.book.read.page.entities.PageDirection
import com.farfarfun.funread.model.ImageProvider
import com.farfarfun.funread.ui.book.read.page.entities.PageImage
import com.farfarfun.funread.ui.book.read.page.ReadView
import com.farfarfun.funread.ui.book.read.page.provider.ChapterProvider
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.isContentScheme
import io.flutter.embedding.android.TransparencyMode
import com.farfarfun.funread.base.readerChannel
import androidx.lifecycle.lifecycleScope
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File

internal val BaseReadBookActivity.readerSurface: ReaderSurface?
    get() = supportFragmentManager.findFragmentById(R.id.read_view) as? ReaderSurface

internal fun ReadBookActivity.installReaderSurface() {
    if (supportFragmentManager.findFragmentById(R.id.read_view) == null) {
        supportFragmentManager.beginTransaction().add(R.id.read_view, ReaderSurface()).commitNow()
    }
}

class ReaderSurface : ReaderPane("readerSurface") {
    override val restoreSystemBars = false
    override val labels = emptyMap<String, Int>()
    override fun shouldAttachEngineToActivity() = false
    override fun getTransparencyMode() = TransparencyMode.transparent
    private val host get() = requireActivity() as ReadBookActivity
    private var menuChannel: MethodChannel? = null
    private var searchChannel: MethodChannel? = null
    private var reader: ReadView? = null
    private var beforeDraw: ViewTreeObserver.OnPreDrawListener? = null
    private var background: Bitmap? = null
    private var backgroundId = 0
    private var lastTurn = emptyMap<String, Any>()
    private var lastFrame: Map<String, Any>? = null
    private var ready = false
    private var pendingNotice: String? = null
    private var font = ""
    private var fontId = 0
    private var nextImage = 0
    private var imageIds = IdentityHashMap<PageImage, Int>()
    private var layoutIds = IdentityHashMap<IntArray, Int>()
    private var nextLayout = 0
    private var imageBook = ReadBook.book

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        val reader = checkNotNull(requireActivity().findViewById<ReadView>(R.id.read_view))
        val engine = checkNotNull(flutterEngine)
        val scope = viewLifecycleOwner.lifecycleScope
        val menu = host.readMenu
        val search = host.searchMenu
        menuChannel = host.readerChannel(engine, scope, "readerMenu", readMenuLabels, menu::settings) { call ->
            when (call.method) {
                "popup" -> (call.arguments as? List<*>)?.let(menu::popupCommand)
                "opened" -> capturePickerBack(null)
                "closed" -> releasePickerBack()
                else -> menu.onReadAction(call.method, call.arguments)
            }
        }
        searchChannel = host.readerChannel(engine, scope, "readerSearch", search.labels, search::settings) {
            search.action(it)
        }
        val text = reader.curPage
        this.reader = reader
        val listener = ViewTreeObserver.OnPreDrawListener {
            if (ready && text.width > 0 && text.height > 0) drawPage(reader, text)
            true
        }
        beforeDraw = listener
        reader.viewTreeObserver.addOnPreDrawListener(listener)
    }

    override fun onDestroyView() {
        reader?.let { owner ->
            beforeDraw?.let { owner.viewTreeObserver.removeOnPreDrawListener(it) }
            owner.curPage.surface = null
        }
        menuChannel?.setMethodCallHandler(null)
        searchChannel?.setMethodCallHandler(null)
        menuChannel = null
        searchChannel = null
        reader = null
        beforeDraw = null
        background = null
        imageIds.clear()
        layoutIds.clear()
        imageBook = null
        lastFrame = null
        ready = false
        pendingNotice = null
        super.onDestroyView()
    }

    internal fun updateNavigation() {
        if (ready) channel.invokeMethod("navigation", host.navigationBackground)
    }

    internal fun updateControls() {
        if (!ready) return
        val capture = reader?.curPage?.longScreenshot == true
        val menu = host.readMenu.visible && !capture
        val search = host.searchMenu.visible && !capture
        channel.invokeMethod("controls", listOf(menu, search))
        if (menu) updateMenu()
        if (search) updateSearch()
    }

    internal fun updateMenu() {
        if (ready) menuChannel?.invokeMethod("state", host.readMenu.state())
    }

    internal fun updateSearch() {
        if (ready) searchChannel?.invokeMethod("state", host.searchMenu.state())
    }

    internal fun notice(message: String?) {
        if (ready) channel.invokeMethod("notice", message) else pendingNotice = message
    }

    override suspend fun handle(call: MethodCall): Any? {
        when (call.method) {
            "ready" -> {
                lastFrame = null
                layoutIds.clear()
                ready = true
                updateNavigation()
                updateControls()
                pendingNotice?.let { notice(it) }
                pendingNotice = null
                reader?.invalidate()
            }
            "press", "preview", "dragScroll", "release" -> {
                val reader = reader ?: return null
                val args = call.arguments as List<*>
                fun point(index: Int) = (args[index] as Number).toFloat()
                when (call.method) {
                    "press" -> reader.press(point(0), point(1))
                    "preview" -> reader.motion.preview(args)
                    "dragScroll" -> reader.motion.dragScroll(args[0] as Int, args[1] == true, args[2] == true)
                    "release" -> reader.motion.release(args)
                }
            }
            "hold", "tap" -> {
                val reader = reader ?: return null
                val hit = call.arguments as? IntArray
                var image: String? = null
                if (hit != null) {
                    if (hit.size != 5) return null
                    val (id, index, row, column, picture) = hit
                    if (index !in 0..2 || (index != 0 && !reader.isScroll)) return null
                    val page = reader.curPage.relativePage(index)
                    if (layoutIds[page.layout] != id) return null
                    val line = page.lines.getOrNull(row) ?: return null
                    if (column !in 0 until line.columnCount) return null
                    if (picture != 0) image = page.images.getOrNull(picture - 1)?.src ?: return null
                    if (call.method == "hold") return reader.onLongPress(TextPos(index, row, column), image)
                }
                if (call.method == "tap") reader.onSingleTapUp(image)
            }
            "selectionMenu" -> reader?.callBack?.showTextActionMenu()
            "cancelGesture" -> reader?.autoPager?.resume()
            "scroll" -> {
                val args = call.arguments as List<*>
                reader?.motion?.advance(
                    (args[0] as Number).toLong(), args[1] as Int, args[2] == true)
            }
            "automatic" -> {
                val args = call.arguments as List<*>
                reader?.autoPager?.advance(args[0] as Int, args[1] as Int)
            }
            "settled" -> reader?.motion?.settled((call.arguments as Number).toLong())
            "painted" -> {
                reader?.curPage?.surface =
                    (view as? ViewGroup)?.descendants?.filterIsInstance<TextureView>()?.firstOrNull()
                reader?.invalidate()
            }
            "cursorDown", "cursorMove", "cursorUp", "cursorCancel" -> {
                val reader = reader?.takeIf { it.isTextSelected } ?: return null
                val host = activity as? ReadBookActivity ?: return null
                when (call.method) {
                    "cursorDown" -> {
                        host.textActionMenu.dismiss()
                        return reader.curPage.cursorState()
                    }
                    "cursorMove" -> reader.curPage.setRange(call.arguments as IntArray)
                    "cursorUp" -> host.showTextActionMenu()
                }
            }
            "numbers" -> {
                val assets = requireContext().assets
                return withContext(Dispatchers.IO) { assets.open("font/number.ttf").use { it.readBytes() } }
            }
            "image" -> {
                if (background != null && call.arguments == backgroundId) {
                    val bitmap = background ?: return null
                    return withContext(Dispatchers.IO) { encode(bitmap) }
                }
                val book = imageBook ?: return null
                if (ReadBook.book !== book) return null
                val column = imageIds.entries.firstOrNull { it.value == call.arguments }?.key ?: return null
                val src = column.src
                val width = column.width.toInt().coerceAtLeast(1)
                val height = column.height.toInt().coerceAtLeast(1)
                return withContext(Dispatchers.IO) {
                    encode(ImageProvider.getImage(book, src, width, height))
                }
            }
            "font" -> {
                val path = font
                if (call.arguments != fontId || path.isEmpty() || path != ReadBookConfig.config.textFont) return null
                val resolver = requireContext().contentResolver
                return withContext(Dispatchers.IO) {
                    if (path.isContentScheme()) resolver.openInputStream(Uri.parse(path))?.use { it.readBytes() }
                    else File(path).readBytes()
                }
            }
        }
        return null
    }

    private fun type(paint: TextPaint): Map<String, Any> {
        val face = paint.typeface
        val weight = if (Build.VERSION.SDK_INT >= 28) face?.weight ?: 400 else if (face?.isBold == true) 700 else 400
        return mapOf("size" to paint.textSize, "weight" to weight, "spacing" to paint.letterSpacing * paint.textSize)
    }

    private fun encode(bitmap: Bitmap) = ByteArrayOutputStream().use {
        check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, it))
        it.toByteArray()
    }

    private fun pageDecor(page: PageView, neighbor: TurnPage?): Map<String, Any> {
        val bitmap = (ReadBookConfig.bg as? BitmapDrawable)?.bitmap
        if (background !== bitmap) {
            background = bitmap
            backgroundId = if (bitmap == null) 0 else ++nextImage
        }
        return page.decor(neighbor) + mapOf(
            "paper" to ReadBookConfig.bgMeanColor,
            "backgroundId" to backgroundId, "opacity" to (ReadBookConfig.config.bgAlpha / 100f * 255).toInt(),
            "inset" to 2.dpToPx(), "border" to 1f.dpToPx()
        )
    }

    private fun drawPage(reader: ReadView, text: PageView) {
        val visible = IdentityHashMap<PageImage, Int>()
        if (imageBook !== ReadBook.book) {
            imageBook = ReadBook.book
            imageIds.clear()
        }
        val layouts = IdentityHashMap<IntArray, Int>()
        val added = mutableMapOf<Int, List<Any>>()
        val frame = pageFrame(text, visible, layouts, added).toMutableMap()
        frame["input"] = reader.input()
        frame["handles"] = listOf(text.startHandle, text.endHandle).mapIndexedNotNull { index, rect ->
            if (rect == null) return@mapIndexedNotNull null
            val label = getString(if (index == 0) R.string.select_start else R.string.select_end)
            listOf(index, rect.left, rect.top, rect.width(), rect.height(), label)
        }
        var turn = emptyMap<String, Any>()
        val motion = reader.motion
        motion.scroll?.let { frame["scroll"] = it }
        if (reader.autoPager.isRunning) frame["automatic"] = reader.autoPager.frame()
        var neighbor: TurnPage? = null
        if (motion.direction != PageDirection.NONE && reader.mode != PageAnim.noAnim) {
            neighbor = if (motion.direction == PageDirection.NEXT) reader.nextPage else reader.prevPage
            turn = motion.frame()
        } else if (reader.autoPager.revealing) {
            neighbor = reader.nextPage
            turn = mapOf("reveal" to true)
        }
        if (neighbor != null) {
            frame["neighbor"] = pageFrame(text, visible, layouts, added, neighbor)
        }
        imageIds = visible
        layoutIds = layouts
        // Keep gesture-only frames small even for pages with thousands of characters.
        if (frame != lastFrame) {
            lastFrame = frame
            channel.invokeMethod("frame", frame + mapOf("turn" to turn, "layouts" to added))
        } else if (turn != lastTurn) {
            channel.invokeMethod("turn", turn)
        }
        lastTurn = turn
    }

    private fun pageFrame(
        text: PageView, visible: IdentityHashMap<PageImage, Int>, layouts: IdentityHashMap<IntArray, Int>,
        added: MutableMap<Int, List<Any>>, neighbor: TurnPage? = null
    ): Map<String, Any> {
        val clip = ChapterProvider.visibleRect
        val pages = mutableListOf<Map<String, Any?>>()
        var pageIndex = 0
        text.visitPages(neighbor) { page, offset ->
            val index = pageIndex++
            val data = page.layout
            if (data.isEmpty()) return@visitPages
            val id = layouts.getOrPut(data) {
                layoutIds[data] ?: (++nextLayout).also { added[it] = listOf(page.text, data) }
            }
            pages.add(mapOf(
                "id" to id, "index" to index, "offset" to offset, "message" to page.isMsgPage,
                "half" to if (page.doublePage) text.width / 2 else -1,
                "first" to page.reading.first, "last" to page.reading.last,
                "highlight" to page.highlight, "range" to page.selection,
                "images" to page.images.map { image ->
                    visible.getOrPut(image) { imageIds[image] ?: ++nextImage }
                }
            ))
        }
        val path = ReadBookConfig.config.textFont
        if (font != path) {
            font = path
            fontId++
        }
        return mapOf(
            "decor" to pageDecor(text, neighbor),
            "pages" to pages, "x" to text.left, "y" to text.top,
            "optimize" to AppConfig.optimizeRender, "ink" to AppConfig.isEInkMode,
            "underline" to (ReadBookConfig.config.underline && ReadBook.book?.isImage != true),
            "wordSpacing" to (Build.VERSION.SDK_INT >= 26 && wordSpacingWorking),
            "visibleHeight" to ChapterProvider.visibleHeight,
            "clip" to listOf(clip.left, clip.top, clip.right, clip.bottom),
            "body" to type(ChapterProvider.contentPaint), "title" to type(ChapterProvider.titlePaint),
            "color" to ReadBookConfig.textColor, "accent" to ThemeConfig.palette.accent,
            "antiAlias" to AppConfig.useAntiAlias, "selection" to text.selectionColor, "stroke" to 1.dpToPx(),
            "font" to if (font.isEmpty()) 0 else fontId, "system" to AppConfig.systemTypefaces,
            "halfSpacing" to (Build.VERSION.SDK_INT >= 35)
        )
    }
}

@delegate:SuppressLint("NewApi")
private val wordSpacingWorking by lazy {
    // issue 3785 3846
    val paint = Paint()
    val text = "一二 三"
    val width1 = paint.measureText(text)
    try {
        paint.wordSpacing = 10f
        val width2 = paint.measureText(text)
        width2 - width1 == 10f
    } catch (e: NoSuchMethodError) {
        false
    }
}
