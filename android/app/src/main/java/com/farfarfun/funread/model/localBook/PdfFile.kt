package com.farfarfun.funread.model.localBook

import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import androidx.core.graphics.createBitmap
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.utils.BitmapUtils
import com.farfarfun.funread.utils.SystemUtils
import java.io.InputStream

class PdfFile(book: Book) : ParsedDocument(book) {
    companion object : BaseLocalBookParse(::PdfFile) {
        const val PAGE_SIZE = 10
    }

    private val renderer = checkNotNull(BookHelp.getBookPFD(book)) { "无法读取 PDF 书籍" }.let { descriptor ->
        try {
            PdfRenderer(descriptor)
        } catch (error: Throwable) {
            runCatching { descriptor.close() }.exceptionOrNull()?.let(error::addSuppressed)
            throw error
        }
    }

    // PdfRenderer takes ownership of the descriptor after successful construction.
    override fun close() = renderer.close()

    private fun render(index: Int): Bitmap? {
        if (index !in 0 until renderer.pageCount) return null
        return renderer.openPage(index).use { page ->
            val width = SystemUtils.screenWidthPx
            val height = (width.toDouble() * page.height / page.width).toInt().coerceAtLeast(1)
            val bitmap = createBitmap(width, height)
            try {
                bitmap.eraseColor(Color.WHITE)
                page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                bitmap
            } catch (error: Throwable) {
                bitmap.recycle()
                throw error
            }
        }
    }

    override fun getContent(chapter: BookChapter): String? {
        val source = chapter.url.removePrefix("pdf_").toIntOrNull() ?: chapter.index
        val range = pdfPages(renderer.pageCount, source, PAGE_SIZE) ?: return null
        return buildString {
            for (index in range[0] until range[1]) append("<img src=\"$index\" >\n")
        }
    }

    override fun getImage(href: String): InputStream? {
        val bitmap = render(href.toIntOrNull() ?: return null) ?: return null
        return try {
            BitmapUtils.toInputStream(bitmap)
        } finally {
            bitmap.recycle()
        }
    }

    override fun getChapterList(): ArrayList<BookChapter> {
        val chapters = arrayListOf<BookChapter>()
        for (page in 0 until renderer.pageCount step PAGE_SIZE) {
            val index = page / PAGE_SIZE
            chapters.add(BookChapter(index = index, title = "分段_$index", url = "pdf_$index", bookUrl = book.bookUrl))
        }
        return chapters
    }

    override fun upBookInfo() {
        writeJpeg { render(0) }
        if (book.name.isEmpty()) book.name = book.originName.replace(".pdf", "")
    }
}
