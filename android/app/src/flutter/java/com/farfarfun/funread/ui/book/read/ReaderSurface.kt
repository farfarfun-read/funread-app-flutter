package com.farfarfun.funread.ui.book.read

import android.graphics.Canvas
import android.graphics.Bitmap
import java.io.ByteArrayOutputStream
import java.util.IdentityHashMap
import android.graphics.Rect
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.text.TextPaint
import android.view.View
import androidx.core.graphics.withTranslation
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.help.book.isImage
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.lib.theme.ThemeStore
import com.farfarfun.funread.model.ReadBook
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
    private var content: ContentTextView? = null
    private var lastFrame: Map<String, Any>? = null
    private var ready = false
    private var font = ""
    private var fontId = 0
    private var nextImage = 0
    private var imageIds = IdentityHashMap<ImageColumn, Int>()
    private var imageBook = ReadBook.book

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        val reader = checkNotNull(requireActivity().findViewById<ReadView>(R.id.read_view))
        val text = checkNotNull(reader.curPage.findViewById<ContentTextView>(R.id.content_text_view))
        content = text
        text.foregroundRenderer = { canvas ->
            val show = ready && !text.longScreenshot
            view.alpha = if (show) 1f else 0f
            if (show) drawText(reader, text, canvas)
            show
        }
        text.invalidate()
    }

    override fun onDestroyView() {
        content?.foregroundRenderer = null
        content?.invalidate()
        imageIds.clear()
        imageBook = null
        content = null
        lastFrame = null
        ready = false
        super.onDestroyView()
    }

    override suspend fun handle(call: MethodCall): Any? {
        when (call.method) {
            "ready" -> {
                lastFrame = null
                ready = true
                content?.invalidate()
            }
            "image" -> {
                val book = imageBook ?: return null
                if (ReadBook.book !== book) return null
                val column = imageIds.entries.firstOrNull { it.value == call.arguments }?.key ?: return null
                val src = column.src
                val width = (column.end - column.start).toInt().coerceAtLeast(1)
                val height = column.textLine.height.toInt().coerceAtLeast(1)
                return withContext(Dispatchers.IO) {
                    val bitmap = ImageProvider.getImage(book, src, width, height)
                    ByteArrayOutputStream().use {
                        check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, it))
                        it.toByteArray()
                    }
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

    private fun drawText(reader: ReadView, text: ContentTextView, canvas: Canvas) {
        val origin = Rect(0, 0, text.width, text.height)
        reader.offsetDescendantRectToMyCoords(text, origin)
        val clip = ChapterProvider.visibleRect
        val lines = ArrayList<Map<String, Any>>()
        val images = ArrayList<Map<String, Any>>()
        val visible = IdentityHashMap<ImageColumn, Int>()
        if (imageBook !== ReadBook.book) {
            imageBook = ReadBook.book
            imageIds.clear()
        }
        val underline = ReadBookConfig.underline && ReadBook.book?.isImage != true
        text.visitPages { page, offset ->
            for (line in page.lines) {
                val top = offset + line.lineTop
                if (top > clip.bottom || top + line.height < clip.top) continue
                val runs = ArrayList<String>()
                val positions = FloatArray(line.columns.size * 3)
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
                    if (column !is TextColumn) {
                        canvas.withTranslation(0f, top) { column.draw(text, this) }
                        continue
                    }
                    val at = runs.size * 3
                    runs.add(column.charData)
                    positions[at] = column.start
                    positions[at + 1] = column.end
                    positions[at + 2] = (if (column.selected) 1f else 0f) +
                        (if (line.isReadAloud || column.isSearchResult) 2f else 0f)
                }
                if (runs.isEmpty()) continue
                lines.add(mapOf(
                    "runs" to runs, "positions" to positions.asList(), "title" to line.isTitle,
                    "top" to top, "base" to offset + line.lineBase, "bottom" to offset + line.lineBottom,
                    "left" to line.lineStart + line.indentWidth, "right" to line.lineEnd,
                    "underline" to (underline && !line.isImage),
                    "ink" to (AppConfig.isEInkMode && (line.isReadAloud || line.searchResultColumnCount > 0))
                ))
            }
        }
        imageIds = visible
        val path = ReadBookConfig.textFont
        if (font != path) {
            font = path
            fontId++
        }
        val frame = mapOf(
            "images" to images, "lines" to lines, "x" to origin.left, "y" to origin.top,
            "clip" to listOf(clip.left, clip.top, clip.right, clip.bottom),
            "body" to type(ChapterProvider.contentPaint), "title" to type(ChapterProvider.titlePaint),
            "color" to ReadBookConfig.textColor, "accent" to ThemeStore.accentColor,
            "selection" to text.selectedPaint.color, "stroke" to 1.dpToPx(),
            "font" to if (font.isEmpty()) 0 else fontId, "system" to AppConfig.systemTypefaces,
            "halfSpacing" to (Build.VERSION.SDK_INT >= 35)
        )
        // Texture updates can trigger another draw of the same content.
        if (frame != lastFrame) {
            lastFrame = frame
            channel.invokeMethod("frame", frame)
        }
    }
}
