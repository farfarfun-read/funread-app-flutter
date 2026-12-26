package com.farfarfun.funread.ui.book.read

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
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.ui.book.read.page.drawStyle
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.lib.theme.ThemeStore
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.book.read.page.TurnPage
import com.farfarfun.funread.ui.book.read.page.PageView
import com.farfarfun.funread.ui.book.read.page.delegate.ScrollPageDelegate
import com.farfarfun.funread.ui.book.read.page.delegate.HorizontalPageDelegate
import com.farfarfun.funread.ui.book.read.page.entities.PageDirection
import com.farfarfun.funread.model.ImageProvider
import com.farfarfun.funread.ui.book.read.page.entities.column.ImageColumn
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
    private var imageIds = IdentityHashMap<ImageColumn, Int>()
    private var imageBook = ReadBook.book

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        val reader = checkNotNull(requireActivity().findViewById<ReadView>(R.id.read_view))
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
        reader = null
        beforeDraw = null
        background = null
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
            "press", "select", "dragTurn", "dragScroll", "release" -> {
                val reader = reader ?: return null
                val args = call.arguments as List<*>
                fun point(index: Int) = (args[index] as Number).toFloat()
                when (call.method) {
                    "press" -> reader.press(point(0), point(1))
                    "select" -> reader.selectText(point(0), point(1))
                    "dragTurn" -> (reader.pageDelegate as? HorizontalPageDelegate)?.drag(
                        args[0] as Int, point(1), point(2), point(3), point(4))
                    "dragScroll" -> (reader.pageDelegate as? ScrollPageDelegate)?.drag(
                        args[0] as Int, args[1] == true, args[2] == true)
                    "release" -> when (val delegate = reader.pageDelegate) {
                        is HorizontalPageDelegate -> delegate.release()
                        is ScrollPageDelegate -> delegate.release(args[0] as Int, args[1] as Int)
                    }
                }
            }
            "hold" -> {
                reader?.onLongPress()
                return reader?.isTextSelected == true
            }
            "tap" -> reader?.onSingleTapUp()
            "selectionMenu" -> reader?.callBack?.showTextActionMenu()
            "cancelGesture" -> reader?.autoPager?.resume()
            "scroll" -> {
                val args = call.arguments as List<*>
                (reader?.pageDelegate as? ScrollPageDelegate)?.advance(
                    (args[0] as Number).toLong(), args[1] as Int, args[2] == true)
            }
            "automatic" -> {
                val args = call.arguments as List<*>
                reader?.autoPager?.advance(args[0] as Int, args[1] as Int)
            }
            "settled" -> (reader?.pageDelegate as? HorizontalPageDelegate)?.settled((call.arguments as Number).toLong())
            "painted" -> {
                reader?.curPage?.surface =
                    (view as? ViewGroup)?.descendants?.filterIsInstance<TextureView>()?.firstOrNull()
                reader?.invalidate()
            }
            "cursorDown", "cursorMove", "cursorUp", "cursorCancel" -> {
                val reader = reader?.takeIf { it.isTextSelected } ?: return null
                val host = activity as? ReadBookActivity ?: return null
                when (call.method) {
                    "cursorDown" -> host.textActionMenu.dismiss()
                    "cursorMove" -> {
                        val args = call.arguments as List<*>
                        reader.curPage.dragHandle(args[0] == 0, (args[1] as Number).toFloat(), (args[2] as Number).toFloat())
                    }
                    else -> {
                        reader.curPage.resetReverseCursor()
                        if (call.method == "cursorUp") host.showTextActionMenu()
                    }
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

    private fun pageDecor(page: PageView, neighbor: TurnPage?): Map<String, Any> {
        val bitmap = (ReadBookConfig.bg as? BitmapDrawable)?.bitmap
        if (background !== bitmap) {
            background = bitmap
            backgroundId = if (bitmap == null) 0 else ++nextImage
        }
        return page.decor(neighbor) + mapOf(
            "paper" to ReadBookConfig.bgMeanColor,
            "backgroundId" to backgroundId, "opacity" to (ReadBookConfig.bgAlpha / 100f * 255).toInt(),
            "inset" to 2.dpToPx(), "border" to 1f.dpToPx()
        )
    }

    private fun drawPage(reader: ReadView, text: PageView) {
        val visible = IdentityHashMap<ImageColumn, Int>()
        if (imageBook !== ReadBook.book) {
            imageBook = ReadBook.book
            imageIds.clear()
        }
        val frame = pageFrame(text, visible).toMutableMap()
        frame["input"] = reader.input()
        frame["handles"] = listOf(text.startHandle, text.endHandle).mapIndexedNotNull { index, rect ->
            if (rect == null) return@mapIndexedNotNull null
            val label = getString(if (index == 0) R.string.select_start else R.string.select_end)
            listOf(index, rect.left, rect.top, rect.width(), rect.height(), label)
        }
        var turn = emptyMap<String, Any>()
        val delegate = reader.pageDelegate
        (delegate as? ScrollPageDelegate)?.motion?.let { frame["scroll"] = it }
        if (reader.autoPager.isRunning) frame["automatic"] = reader.autoPager.frame()
        var neighbor: TurnPage? = null
        if (delegate is HorizontalPageDelegate && delegate.isRunning && delegate.mDirection != PageDirection.NONE &&
            delegate.animated) {
            neighbor = if (delegate.mDirection == PageDirection.NEXT) reader.nextPage else reader.prevPage
            turn = delegate.frame()
        } else if (reader.autoPager.revealing) {
            neighbor = reader.nextPage
            turn = mapOf("reveal" to true)
        }
        if (neighbor != null) {
            frame["neighbor"] = pageFrame(text, visible, neighbor)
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
        text: PageView, visible: IdentityHashMap<ImageColumn, Int>, neighbor: TurnPage? = null
    ): Map<String, Any> {
        val clip = ChapterProvider.visibleRect
        val lines = ArrayList<Map<String, Any>>()
        val images = ArrayList<Map<String, Any>>()
        text.visitPages(neighbor) { page, offset ->
            for (line in page.lines) {
                val top = offset + line.lineTop
                if (top > clip.bottom || top + line.height < clip.top) continue
                val runs = ArrayList<String>()
                val style = line.drawStyle()
                val whole = style.whole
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
                    "underline" to style.underline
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
            "decor" to pageDecor(text, neighbor),
            "images" to images, "lines" to lines, "x" to text.left, "y" to text.top,
            "clip" to listOf(clip.left, clip.top, clip.right, clip.bottom),
            "body" to type(ChapterProvider.contentPaint), "title" to type(ChapterProvider.titlePaint),
            "color" to ReadBookConfig.textColor, "accent" to ThemeStore.accentColor,
            "antiAlias" to AppConfig.useAntiAlias, "selection" to text.selectionColor, "stroke" to 1.dpToPx(),
            "font" to if (font.isEmpty()) 0 else fontId, "system" to AppConfig.systemTypefaces,
            "halfSpacing" to (Build.VERSION.SDK_INT >= 35)
        )
    }
}
