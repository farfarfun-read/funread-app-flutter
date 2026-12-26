package com.farfarfun.funread.ui.book.read.page.provider

import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import com.farfarfun.funread.api.pageBreak
import com.farfarfun.funread.api.BodyPart
import com.farfarfun.funread.api.bodyParts
import com.farfarfun.funread.api.imageFrame
import android.os.Build
import com.farfarfun.funread.api.measureParagraph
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

    private val stringBuilder = StringBuilder()

    private val paragraphIndent = ReadBookConfig.paragraphIndent
    private val titleMode = ReadBookConfig.titleMode
    private val useZhLayout = ReadBookConfig.useZhLayout
    private val isMiddleTitle = ReadBookConfig.isMiddleTitle
    private val textFullJustify = ReadBookConfig.textFullJustify
    private val imageStyle = book.getImageStyle()
    private val singleImage = imageStyle.equals(Book.imgStyleSingle, true)
    private val inlineImage = imageStyle.equals(Book.imgStyleText, true)
    private val pageAnim = book.getPageAnim()

    private var pendingTextPage = TextPage()

    private val bookChapter inline get() = textChapter.chapter
    private val displayTitle inline get() = textChapter.title
    private val chaptersSize inline get() = textChapter.chaptersSize

    private var durY = 0f
    private var absStartX = paddingLeft
    private var floatArray = FloatArray(128)

    private var isCompleted = false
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
        }.onFinally {
            isCompleted = true
        }
        job.start()
    }

    fun setProgressListener(l: LayoutProgressListener?) {
        try {
            if (isCompleted) {
                // no op
            } else if (exception != null) {
                l?.onLayoutException(exception!!)
            } else {
                listener = l
            }
        } catch (e: Exception) {
            e.printStackTrace()
            AppLog.put("调用布局进度监听回调出错\n${e.localizedMessage}", e)
        }
    }

    fun cancel() {
        job.cancel()
        listener = null
    }

    private fun onPageCompleted() {
        val textPage = pendingTextPage
        val previous = textPages.lastOrNull()?.lines?.lastOrNull()
        val page = IntArray(2 + textPage.lineSize * 5)
        page[0] = textPage.leftLineSize
        page[1] = textPage.height.toRawBits()
        textPage.lines.forEachIndexed { i, line ->
            val at = 2 + i * 5
            page[at] = if (line.isParagraphEnd) line.pagePosition.inv() else line.pagePosition
            page[at + 1] = if (line.isImage) 1 else 0
            page[at + 2] = line.lineTop.toRawBits()
            page[at + 3] = line.lineBase.toRawBits()
            page[at + 4] = line.lineBottom.toRawBits()
        }
        check(NativeCore.finishPage(page, previous?.chapterPosition ?: 0,
            previous?.run { if (isParagraphEnd) charSize.inv() else charSize } ?: 0,
            previous?.paragraphNum ?: 0, contentPaintTextHeight * lineSpacingExtra, visibleHeight,
            ChapterProvider.visibleBottom, ReadBookConfig.textBottomJustify))
        textPage.leftLineSize = page[0]
        textPage.height = Float.fromBits(page[1])
        textPage.lines.forEachIndexed { i, line ->
            val at = 2 + i * 5
            line.chapterPosition = page[at]
            line.paragraphNum = page[at + 1]
            line.lineTop = Float.fromBits(page[at + 2])
            line.lineBase = Float.fromBits(page[at + 3])
            line.lineBottom = Float.fromBits(page[at + 4])
        }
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

    /**
     * 获取拆分完的章节数据
     */
    private suspend fun getTextChapter() {
        val contents = bookContent.textList
        NativeCore.chapterTitles(displayTitle.toCharArray(), titleMode == 2, bookChapter.isVolume,
            contents.isEmpty(), AppConfig.enableReview)?.let { titles ->
            for (title in titles) {
                setTypeText(title, isTitle = true)
                endParagraph()
            }
            durY += titleBottomSpacing
            if (singleImage && pendingTextPage.lines.isNotEmpty() && contents.isNotEmpty()) prepareNextPageIfNeed()
        }
        var pendingBreak = false
        for (content in contents) {
            currentCoroutineContext().ensureActive()
            if (inlineImage) {
                val parts = NativeCore.inlineParagraph(content.toCharArray()).iterator()
                setTypeText(parts.next(), images = parts)
            } else {
                val parts = bodyParts(content, singleImage, pendingBreak)
                pendingBreak = parts[0] != 0
                for (i in 1 until parts.size step 3) {
                    currentCoroutineContext().ensureActive()
                    val start = parts[i + 1]
                    val end = parts[i + 2]
                    when (BodyPart.entries[parts[i]]) {
                        BodyPart.BREAK -> prepareNextPageIfNeed()
                        BodyPart.IMAGE -> setTypeImage(content.substring(start, end))
                        BodyPart.TEXT -> {
                            val text = content.substring(start, end)
                            val review = end == content.length && AppConfig.enableReview
                            setTypeText(if (review) text + ChapterProvider.reviewChar else text, isFirstLine = start == 0)
                        }
                    }
                }
            }
            endParagraph()
        }
        if (pendingTextPage.lines.isEmpty() && textPages.isEmpty()) {
            // Keep a valid cursor for a chapter with neither a visible title nor a drawable row.
            setTypeText(" ")
            pendingTextPage.lines.lastOrNull()?.isParagraphEnd = true
        }
        val textPage = pendingTextPage
        val endPadding = 20.dpToPx()
        val durYPadding = durY + endPadding
        if (textPage.height < durYPadding) {
            textPage.height = durYPadding
        } else {
            textPage.height += endPadding
        }
        textPage.text = stringBuilder.toString()
        currentCoroutineContext().ensureActive()
        if (textPage.lines.isNotEmpty()) onPageCompleted()
        onCompleted()
    }

    /**
     * 排版图片
     */
    private suspend fun setTypeImage(src: String) {
        val size = ImageProvider.getImageSize(book, src, ReadBook.bookSource)
        if (size.width > 0 && size.height > 0 && visibleWidth > 0 && visibleHeight > 0) {
            prepareNextPageIfNeed(durY)
            val (start, end, top, bottom, advance) = imageFrame(
                size.width, size.height, visibleWidth, visibleHeight, durY, imageStyle,
                asynchronous = true, scroll = pageAnim == PageAnim.scrollPageAnim
            )
            if (advance != 0f) prepareNextPageIfNeed()
            val textLine = TextLine(isImage = true)
            textLine.text = " "
            textLine.lineTop = top + paddingTop
            durY = bottom
            textLine.lineBottom = bottom + paddingTop
            textLine.addColumn(
                ImageColumn(start = absStartX + start, end = absStartX + end, src = src)
            )
            textLine.pagePosition = stringBuilder.length
            stringBuilder.append(" ") // 确保翻页时索引计算正确
            pendingTextPage.addLine(textLine)
        }
        durY += contentPaintTextHeight * paragraphSpacing / 10f
    }

    /**
     * 排版文字
     */
    @Suppress("DEPRECATION")
    private suspend fun setTypeText(
        text: String, isTitle: Boolean = false, isFirstLine: Boolean = true, images: Iterator<String>? = null
    ) {
        val textPaint = if (isTitle) titlePaint else contentPaint
        val textHeight = if (isTitle) titlePaintTextHeight else contentPaintTextHeight
        val fontMetrics = if (isTitle) titlePaintFontMetrics else contentPaintFontMetrics
        val widthsArray = allocateFloatArray(text.length)
        textPaint.getTextWidthsCompat(text, widthsArray)
        val ends = if (useZhLayout) null else {
            val layout = StaticLayout(text, textPaint, visibleWidth, Layout.Alignment.ALIGN_NORMAL, 0f, 0f, true)
            IntArray(layout.lineCount, layout::getLineEnd)
        }
        val rows = measureParagraph(
            text, widthsArray, ends, if (!useZhLayout) 0f else if (isTitle) titleCharWidth else bodyCharWidth,
            absStartX, visibleWidth, viewWidth, paddingLeft, doublePage,
            pendingTextPage.lineSize, pendingTextPage.leftLineSize,
            paragraphIndent.length, indentCharWidth, textPaint.textSize, paddingTop, fontMetrics.descent,
            textHeight, lineSpacingExtra, paragraphSpacing, visibleHeight, durY,
            titleTopSpacing, textPages.isEmpty(), pendingTextPage.lines.firstOrNull()?.lineTop ?: Float.NaN,
            isTitle, isMiddleTitle, isTitle && bookChapter.isVolume, isTitle && bookContent.textList.isEmpty(),
            singleImage, isFirstLine, textFullJustify
        )
        val shift = rows.float()
        if (shift != 0f) {
            pendingTextPage.lines.forEach {
                it.lineTop -= shift
                it.lineBase -= shift
                it.lineBottom -= shift
            }
        }
        durY = rows.float()
        val paragraphEnd = rows.float()
        var lineStart = 0
        while (rows.hasRow) {
            applyBreak(rows.int(), rows.int(), rows.int())
            val after = rows.float()
            val lineEnd = rows.int()
            val lineText = text.substring(lineStart, lineEnd)
            lineStart = lineEnd
            val textLine = TextLine(
                text = lineText,
                lineTop = rows.float(), lineBase = rows.float(), lineBottom = rows.float(),
                isLeftLine = rows.int() != 0, isTitle = isTitle,
                startX = rows.float(),
                indentWidth = rows.float(),
                indentSize = rows.float().toInt(),
                wordSpacing = rows.float(),
                extraLetterSpacing = rows.float(),
                extraLetterSpacingOffsetX = rows.float(),
                exceed = rows.float() != 0f
            )
            rows.columns(lineText, textLine.indentSize, ChapterProvider.indentChar) { char, start, end ->
                if (images != null && char == ChapterProvider.srcReplaceChar) {
                    val src = images.next()
                    ImageProvider.cacheImage(book, src, ReadBook.bookSource)
                    textLine.addColumn(ImageColumn(start, end, src))
                } else {
                    textLine.addColumn(TextColumn(start, end, char))
                }
            }
            textLine.pagePosition = stringBuilder.length
            stringBuilder.append(lineText)
            val textPage = pendingTextPage
            textPage.addLine(textLine)
            durY = after
            if (textPage.height < durY) {
                textPage.height = durY
            }
        }
        durY = paragraphEnd
    }

    private fun endParagraph() {
        val line = pendingTextPage.lines.lastOrNull() ?: return
        line.isParagraphEnd = true
        stringBuilder.append('\n')
    }

    private suspend fun prepareNextPageIfNeed(requestHeight: Float = -1f) {
        val page = pendingTextPage
        val (action, nextX, left) = pageBreak(
            requestHeight, visibleHeight, doublePage, absStartX, viewWidth, paddingLeft,
            page.lineSize, page.leftLineSize
        )
        applyBreak(action, nextX, left)
    }

    private suspend fun applyBreak(action: Int, nextX: Int, left: Int) {
        val page = pendingTextPage
        // Stay, reset an empty page, switch columns, or publish the page.
        if (action == 0) return
        if (page.height < durY) page.height = durY
        page.leftLineSize = left
        if (action == 3) {
            page.text = stringBuilder.toString()
            currentCoroutineContext().ensureActive()
            onPageCompleted()
            pendingTextPage = TextPage()
            stringBuilder.clear()
        }
        absStartX = nextX
        durY = 0f
    }

    private fun allocateFloatArray(size: Int): FloatArray {
        if (size > floatArray.size) {
            floatArray = FloatArray(size)
        }
        return floatArray
    }
}
