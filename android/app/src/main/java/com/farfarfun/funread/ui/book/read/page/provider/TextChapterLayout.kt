package com.farfarfun.funread.ui.book.read.page.provider

import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.os.Build
import com.farfarfun.funread.api.Typography
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.model.LayoutHost
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.PageAnim
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.help.book.BookContent
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.getBookSource
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.ImageProvider
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.book.read.page.entities.TextChapter
import com.farfarfun.funread.ui.book.read.page.entities.TextLine
import com.farfarfun.funread.ui.book.read.page.entities.TextPage
import com.farfarfun.funread.ui.book.read.page.entities.column.ImageColumn
import com.farfarfun.funread.ui.book.read.page.entities.column.TextColumn
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.getTextWidthsCompat
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch

class TextChapterLayout(
    scope: CoroutineScope,
    private val textChapter: TextChapter,
    private val textPages: ArrayList<TextPage>,
    private val book: Book,
    private val bookContent: BookContent,
) {

    @Volatile
    private var listener: LayoutProgressListener? = textChapter

    private val paddingLeft = ChapterProvider.paddingLeft
    private val paddingTop = ChapterProvider.paddingTop

    private val titlePaint = ChapterProvider.titlePaint
    private val titlePaintTextHeight = ChapterProvider.titlePaintTextHeight
    private val titlePaintFontMetrics = ChapterProvider.titlePaintFontMetrics

    private val contentPaint = ChapterProvider.contentPaint
    private val contentPaintTextHeight = ChapterProvider.contentPaintTextHeight
    private val contentPaintFontMetrics = ChapterProvider.contentPaintFontMetrics

    private val titleTopSpacing = ChapterProvider.titleTopSpacing
    private val titleBottomSpacing = ChapterProvider.titleBottomSpacing
    private val lineSpacingExtra = ChapterProvider.lineSpacingExtra
    private val paragraphSpacing = ChapterProvider.paragraphSpacing

    private val visibleHeight = ChapterProvider.visibleHeight
    private val visibleWidth = ChapterProvider.visibleWidth

    private val viewWidth = ChapterProvider.viewWidth
    private val doublePage = ChapterProvider.doublePage
    private val indentCharWidth = ChapterProvider.indentCharWidth
    private val titleCharWidth by lazy { titlePaint.chineseWidth() }
    private val bodyCharWidth by lazy { contentPaint.chineseWidth() }

    private fun TextPaint.chineseWidth(): Float {
        val width = measureText("我")
        return if (Build.VERSION.SDK_INT >= 35) width + letterSpacing * textSize else width
    }

    private val paragraphIndent = ReadBookConfig.paragraphIndent
    private val titleMode = ReadBookConfig.titleMode
    private val useZhLayout = ReadBookConfig.useZhLayout
    private val isMiddleTitle = ReadBookConfig.isMiddleTitle
    private val textFullJustify = ReadBookConfig.textFullJustify
    private val imageStyle = book.getImageStyle()
    private val singleImage = imageStyle.equals(Book.imgStyleSingle, true)
    private val inlineImage = imageStyle.equals(Book.imgStyleText, true)
    private val pageAnim = book.getPageAnim()

    private val bookChapter inline get() = textChapter.chapter
    private val displayTitle inline get() = textChapter.title
    private val chaptersSize inline get() = textChapter.chaptersSize

    private val visibleBottom = ChapterProvider.visibleBottom
    private val justifyBottom = ReadBookConfig.textBottomJustify
    private val review = AppConfig.enableReview
    private val job: Coroutine<*>
    private val pagesReady = CompletableDeferred<Boolean>()

    suspend fun awaitPages(): Boolean = pagesReady.await()

    var exception: Throwable? = null

    var channel = Channel<TextPage>(Channel.UNLIMITED)


    init {
        job = Coroutine.async(
            scope,
            start = CoroutineStart.LAZY,
            executeContext = IO
        ) {
            launch {
                val bookSource = book.getBookSource() ?: return@launch
                BookHelp.saveImages(bookSource, book, bookChapter, bookContent.toString())
            }
            getTextChapter()
        }.onError {
            exception = it
            onException(it)
        }.onCancel {
            pagesReady.complete(false)
            channel.cancel()
        }
        job.start()
    }

    fun cancel() {
        job.cancel()
        listener = null
    }

    private fun onPageCompleted(textPage: TextPage) {
        textPage.index = textPages.size
        textPage.chapterIndex = bookChapter.index
        textPage.chapterSize = chaptersSize
        textPage.title = displayTitle
        textPage.doublePage = doublePage
        textPage.paddingTop = paddingTop
        textPage.isCompleted = true
        textPage.textChapter = textChapter
        textPages.add(textPage)
        channel.trySend(textPage)
        try {
            listener?.onLayoutPageCompleted(textPages.lastIndex, textPage)
        } catch (e: Exception) {
            e.printStackTrace()
            AppLog.put("调用布局进度监听回调出错\n${e.localizedMessage}", e)
        }
    }

    private fun onCompleted() {
        try {
            listener?.onLayoutCompleted()
        } catch (e: Exception) {
            e.printStackTrace()
            AppLog.put("调用布局进度监听回调出错\n${e.localizedMessage}", e)
        } finally {
            pagesReady.complete(textChapter.isCompleted)
            channel.close()
            listener = null
        }
    }

    private fun onException(e: Throwable) {
        pagesReady.complete(false)
        channel.close(e)
        if (e is CancellationException) {
            listener = null
            return
        }
        try {
            listener?.onLayoutException(e)
        } catch (e: Exception) {
            e.printStackTrace()
            AppLog.put("调用布局进度监听回调出错\n${e.localizedMessage}", e)
        } finally {
            listener = null
        }
    }

    private suspend fun getTextChapter() {
        val context = currentCoroutineContext()
        val host = object : LayoutHost {
            private var advances = FloatArray(128)

            override fun widths(text: String, title: Boolean): FloatArray {
                context.ensureActive()
                if (advances.size < text.length) advances = FloatArray(text.length)
                (if (title) titlePaint else contentPaint).getTextWidthsCompat(text, advances)
                return advances
            }

            @Suppress("DEPRECATION")
            override fun lineEnds(text: String, title: Boolean): IntArray? {
                if (useZhLayout) return null
                val paint = if (title) titlePaint else contentPaint
                val layout = StaticLayout(text, paint, visibleWidth, Layout.Alignment.ALIGN_NORMAL, 0f, 0f, true)
                return IntArray(layout.lineCount, layout::getLineEnd)
            }

            override fun page(text: String, images: Array<String>, data: IntArray) {
                context.ensureActive()
                onPageCompleted(decodePage(text, images.iterator(), data))
            }
        }
        val contents = bookContent.textList
        val id = NativeCore.openLayout(
            visibleWidth, viewWidth, paddingLeft, paddingTop, doublePage, visibleHeight, visibleBottom,
            paragraphIndent.length, indentCharWidth,
            contentPaintTextHeight, contentPaintFontMetrics.descent, contentPaint.textSize,
            if (useZhLayout) bodyCharWidth else 0f,
            titlePaintTextHeight, titlePaintFontMetrics.descent, titlePaint.textSize,
            if (useZhLayout) titleCharWidth else 0f,
            lineSpacingExtra, paragraphSpacing, titleTopSpacing, titleBottomSpacing, 20.dpToPx(),
            isMiddleTitle, textFullJustify, justifyBottom, titleMode == 2, bookChapter.isVolume,
            contents.isEmpty(), review, inlineImage, singleImage, imageStyle.equals(Book.imgStyleFull, true),
            pageAnim == PageAnim.scrollPageAnim
        )
        check(id > 0)
        try {
            check(NativeCore.layoutBlock(id, displayTitle.toCharArray(), null, host))
            for (content in contents) {
                context.ensureActive()
                val sizes = if ("<img" in content) imageSizes(content) else null
                check(NativeCore.layoutBlock(id, content.toCharArray(), sizes, host))
            }
            context.ensureActive()
            check(NativeCore.layoutBlock(id, null, null, host))
        } finally {
            NativeCore.closeDocument(id, null)
        }
        onCompleted()
    }

    private suspend fun imageSizes(text: String): IntArray? {
        val tags = AppPattern.images(text).toList()
        if (inlineImage) {
            for (tag in tags) ImageProvider.cacheImage(book, tag.src, ReadBook.bookSource)
            return null
        }
        val sizes = IntArray(tags.size * 2)
        for ((i, tag) in tags.withIndex()) {
            val size = ImageProvider.getImageSize(book, tag.src, ReadBook.bookSource)
            sizes[i * 2] = size.width
            sizes[i * 2 + 1] = size.height
        }
        return sizes
    }

    // Page header, five vertical/position fields per line, then variable-width column records.
    private fun decodePage(text: String, images: Iterator<String>, data: IntArray): TextPage {
        val page = TextPage(text = text, leftLineSize = data[1], height = Float.fromBits(data[2]))
        val rows = Typography(data, 3 + 5 * data[0])
        repeat(data[0]) { i ->
            val at = 3 + 5 * i
            val offset = rows.int()
            val start = if (offset < 0) offset.inv() else offset
            val value = text.substring(start, start + rows.int())
            val kind = rows.int()
            val line = TextLine(
                text = value, chapterPosition = data[at], paragraphNum = data[at + 1],
                lineTop = Float.fromBits(data[at + 2]), lineBase = Float.fromBits(data[at + 3]),
                lineBottom = Float.fromBits(data[at + 4]), pagePosition = start, isParagraphEnd = offset < 0,
                isImage = kind == 8, isTitle = kind and 1 != 0, isLeftLine = kind == 8 || kind and 2 != 0
            )
            if (line.isImage) {
                line.addColumn(ImageColumn(rows.float(), rows.float(), images.next()))
            } else {
                line.startX = rows.float()
                line.indentWidth = rows.float()
                line.indentSize = rows.float().toInt()
                line.wordSpacing = rows.float()
                line.extraLetterSpacing = rows.float()
                line.extraLetterSpacingOffsetX = rows.float()
                line.exceed = rows.float() != 0f
                rows.columns(value, line.indentSize, ChapterProvider.indentChar) { char, left, right ->
                    if (kind and 4 != 0 && char == ChapterProvider.srcReplaceChar) {
                        line.addColumn(ImageColumn(left, right, images.next()))
                    } else {
                        line.addColumn(TextColumn(left, right, char))
                    }
                }
            }
            page.addLine(line)
        }
        check(!rows.hasRow && !images.hasNext())
        return page
    }
}
