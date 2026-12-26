package com.farfarfun.funread.ui.book.read

import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.ColorDrawable
import android.view.ViewTreeObserver
import android.graphics.Bitmap
import java.io.ByteArrayOutputStream
import java.util.IdentityHashMap
import android.graphics.Rect
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.text.TextPaint
import android.view.View
import androidx.core.view.isVisible
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.ui.book.read.page.checkFastDraw
import com.farfarfun.funread.ui.book.read.page.inkUnderline
import com.farfarfun.funread.ui.book.read.page.readerUnderline
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.lib.theme.ThemeStore
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.ui.book.read.page.PageView
import com.farfarfun.funread.ui.book.read.page.delegate.CoverPageDelegate
import com.farfarfun.funread.ui.book.read.page.delegate.LinearPageDelegate
import com.farfarfun.funread.ui.book.read.page.delegate.SimulationPageDelegate
import com.farfarfun.funread.ui.book.read.page.entities.PageDirection
import com.farfarfun.funread.model.ImageProvider
import com.farfarfun.funread.ui.book.read.page.entities.column.ImageColumn
import com.farfarfun.funread.ui.book.read.page.ContentTextView
import com.farfarfun.funread.ui.book.read.page.ReadView
import com.farfarfun.funread.ui.book.read.page.entities.column.TextColumn
import com.farfarfun.funread.ui.book.read.page.provider.ChapterProvider
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.isContentScheme
import io.flutter.embedding.android.TransparencyMode
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File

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
    private var reader: ReadView? = null
    private var handles = emptyList<View>()
    private var beforeDraw: ViewTreeObserver.OnPreDrawListener? = null
    private var background: Bitmap? = null
    private var backgroundId = 0
    private var painted = false
    private var lastTurn = emptyMap<String, Any>()
    private var lastFrame: Map<String, Any>? = null
    private var ready = false
    private var pendingNotice: String? = null
    private var font = ""
    private var fontId = 0
    private var nextImage = 0
    private var imageIds = IdentityHashMap<ImageColumn, Int>()
    private var imageBook = ReadBook.book

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        val reader = checkNotNull(requireActivity().findViewById<ReadView>(R.id.read_view))
        val text = reader.curPage.contentView
        this.reader = reader
        handles = listOf(R.id.cursor_left, R.id.cursor_right).map {
            checkNotNull(requireActivity().findViewById<View>(it))
        }
        view.alpha = 0f
        val listener = ViewTreeObserver.OnPreDrawListener {
            val show = ready && !text.longScreenshot && text.width > 0 && text.height > 0
            if (show) drawPage(reader, text)
            val active = show && painted
            if (reader.curPage.flutterPaints != active) {
                reader.curPage.flutterPaints = active
                view.alpha = if (active) 1f else 0f
            }
            true
        }
        beforeDraw = listener
        reader.viewTreeObserver.addOnPreDrawListener(listener)
    }

    override fun onDestroyView() {
        reader?.let { owner ->
            beforeDraw?.let { owner.viewTreeObserver.removeOnPreDrawListener(it) }
            owner.curPage.flutterPaints = false
        }
        reader = null
        handles = emptyList()
        beforeDraw = null
        background = null
        painted = false
        imageIds.clear()
        imageBook = null
        lastFrame = null
        ready = false
        pendingNotice = null
        super.onDestroyView()
    }

    internal fun notice(message: String?) {
        if (ready) channel.invokeMethod("notice", message) else pendingNotice = message
    }

    override suspend fun handle(call: MethodCall): Any? {
        when (call.method) {
            "ready" -> {
                lastFrame = null
                ready = true
                pendingNotice?.let { notice(it) }
                pendingNotice = null
                reader?.invalidate()
            }
            "painted" -> {
                painted = true
                reader?.invalidate()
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
                val width = (column.end - column.start).toInt().coerceAtLeast(1)
                val height = column.textLine.height.toInt().coerceAtLeast(1)
                return withContext(Dispatchers.IO) {
                    encode(ImageProvider.getImage(book, src, width, height))
                }
            }
            "font" -> {
                val path = font
                if (call.arguments != fontId || path.isEmpty() || path != ReadBookConfig.textFont) return null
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

    private fun pageDecor(page: PageView): Map<String, Any> {
        fun bounds(view: View): Rect = Rect(0, 0, view.width, view.height).also {
            page.offsetDescendantRectToMyCoords(view, it)
        }
        val slots = page.slots.mapNotNull { slot ->
            if (!slot.isVisible || !(slot.parent as View).isVisible || slot.tag == null) return@mapNotNull null
            val rect = bounds(slot)
            mapOf(
                "value" to slot.text.toString(), "battery" to slot.isBattery, "size" to slot.textSize,
                "color" to slot.currentTextColor, "x" to rect.left + slot.paddingLeft,
                "top" to rect.top, "bottom" to rect.bottom, "base" to rect.top + slot.baseline,
                "width" to (slot.width - slot.paddingLeft - slot.paddingRight).coerceAtLeast(0)
            )
        }
        val rules = listOf(R.id.vw_top_divider, R.id.vw_bottom_divider).mapNotNull { id ->
            val divider = page.findViewById<View>(id) ?: return@mapNotNull null
            if (!divider.isVisible) return@mapNotNull null
            val rect = bounds(divider)
            listOf(rect.left, rect.top, rect.right, rect.bottom, (divider.background as ColorDrawable).color)
        }
        val bitmap = (ReadBookConfig.bg as? BitmapDrawable)?.bitmap
        if (background !== bitmap) {
            background = bitmap
            backgroundId = if (bitmap == null) 0 else ++nextImage
        }
        return mapOf(
            "slots" to slots, "rules" to rules, "paper" to ReadBookConfig.bgMeanColor,
            "backgroundId" to backgroundId, "opacity" to (ReadBookConfig.bg?.alpha ?: 255),
            "inset" to 2.dpToPx(), "border" to 1f.dpToPx()
        )
    }

    private fun drawPage(reader: ReadView, text: ContentTextView) {
        val visible = IdentityHashMap<ImageColumn, Int>()
        if (imageBook !== ReadBook.book) {
            imageBook = ReadBook.book
            imageIds.clear()
        }
        val frame = pageFrame(reader.curPage, text, visible).toMutableMap()
        frame["handles"] = handles.mapIndexedNotNull { index, handle ->
            if (!handle.isVisible || handle.width == 0) return@mapIndexedNotNull null
            listOf(index, handle.x, handle.y, handle.width, handle.height)
        }
        var turn = emptyMap<String, Any>()
        val delegate = reader.pageDelegate
        val reveal = reader.autoPager.revealHeight
        var neighbor: PageView? = null
        if (reveal != null) {
            neighbor = reader.nextPage
            turn = mapOf("reveal" to reveal)
        } else if (delegate is SimulationPageDelegate && delegate.isRunning && delegate.mDirection != PageDirection.NONE) {
            neighbor = if (delegate.mDirection == PageDirection.NEXT) reader.nextPage else reader.prevPage
            turn = delegate.frame()
        } else if (delegate is LinearPageDelegate && delegate.isRunning && delegate.mDirection != PageDirection.NONE) {
            val forward = delegate.mDirection == PageDirection.NEXT
            val cover = delegate is CoverPageDelegate
            val layers = NativeCore.turnLayers(reader.width, reader.touchX - reader.startX, forward, cover)
            if (layers != null) {
                neighbor = if (forward) reader.nextPage else reader.prevPage
                turn = mapOf("layers" to layers.asList(), "forward" to forward, "cover" to cover)
            }
        }
        if (neighbor != null) {
            val other = neighbor.contentView
            frame["neighbor"] = pageFrame(neighbor, other, visible)
        }
        imageIds = visible
        // Keep gesture-only frames small even for pages with thousands of characters.
        if (frame != lastFrame) {
            lastFrame = frame
            channel.invokeMethod("frame", frame + ("turn" to turn))
        } else if (turn != lastTurn) {
            channel.invokeMethod("turn", turn)
        }
        lastTurn = turn
    }

    private fun pageFrame(
        owner: PageView, text: ContentTextView, visible: IdentityHashMap<ImageColumn, Int>
    ): Map<String, Any> {
        val origin = Rect(0, 0, text.width, text.height)
        owner.offsetDescendantRectToMyCoords(text, origin)
        val clip = ChapterProvider.visibleRect
        val lines = ArrayList<Map<String, Any>>()
        val images = ArrayList<Map<String, Any>>()
        val underline = readerUnderline
        text.visitPages { page, offset ->
            for (line in page.lines) {
                val top = offset + line.lineTop
                if (top > clip.bottom || top + line.height < clip.top) continue
                val runs = ArrayList<String>()
                val whole = line.checkFastDraw()
                val positions = ArrayList<Float>()
                for (column in line.columns) {
                    if (column is ImageColumn) {
                        val token = imageIds[column] ?: ++nextImage
                        visible[column] = token
                        images.add(mapOf(
                            "id" to token, "left" to column.start, "top" to top,
                            "width" to column.end - column.start, "height" to line.height, "block" to line.isImage
                        ))
                        continue
                    }
                    if (column !is TextColumn) continue
                    if (whole && !column.selected) continue
                    if (!whole) runs.add(column.charData)
                    positions.add(column.start)
                    positions.add(column.end)
                    positions.add((if (column.selected) 1f else 0f) +
                        (if (line.isReadAloud || column.isSearchResult) 2f else 0f))
                }
                if (!whole && runs.isEmpty()) continue
                val row = mutableMapOf<String, Any>(
                    "runs" to runs, "positions" to positions, "title" to line.isTitle,
                    "top" to top, "base" to offset + line.lineBase, "bottom" to offset + line.lineBottom,
                    "left" to line.lineStart + line.indentWidth, "right" to line.lineEnd,
                    "underline" to (underline && !line.isImage),
                    "ink" to line.inkUnderline
                )
                if (whole) {
                    row["text"] = line.text.drop(line.indentSize)
                    row["start"] = line.startX
                    row["offset"] = line.extraLetterSpacingOffsetX
                    row["extra"] = line.extraLetterSpacing
                    row["words"] = line.wordSpacing
                    row["accent"] = line.isReadAloud
                }
                lines.add(row)
            }
        }
        val path = ReadBookConfig.textFont
        if (font != path) {
            font = path
            fontId++
        }
        return mapOf(
            "decor" to pageDecor(owner),
            "images" to images, "lines" to lines, "x" to origin.left, "y" to origin.top,
            "clip" to listOf(clip.left, clip.top, clip.right, clip.bottom),
            "body" to type(ChapterProvider.contentPaint), "title" to type(ChapterProvider.titlePaint),
            "color" to ReadBookConfig.textColor, "accent" to ThemeStore.accentColor,
            "selection" to text.selectedPaint.color, "stroke" to 1.dpToPx(),
            "font" to if (font.isEmpty()) 0 else fontId, "system" to AppConfig.systemTypefaces,
            "halfSpacing" to (Build.VERSION.SDK_INT >= 35)
        )
    }
}
