package com.farfarfun.funread.ui.book.read.page.provider

import android.graphics.Paint
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import com.farfarfun.funread.api.pageBreak
import com.farfarfun.funread.api.linePositions
import com.farfarfun.funread.api.BodyPart
import com.farfarfun.funread.api.bodyParts
import com.farfarfun.funread.api.imageFrame
import android.os.Build
import com.farfarfun.funread.api.breakZhLines
import com.farfarfun.funread.api.paragraphPlan
import com.farfarfun.funread.api.lineGeometry
import com.farfarfun.funread.api.measuredClusters
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.constant.PageAnim
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.book.BookContent
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.getBookSource
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.model.ImageProvider
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.book.read.page.entities.TextChapter
import com.farfarfun.funread.ui.book.read.page.entities.TextLine
import com.farfarfun.funread.ui.book.read.page.entities.TextPage
import com.farfarfun.funread.ui.book.read.page.entities.column.ImageColumn
import com.farfarfun.funread.ui.book.read.page.entities.column.TextColumn
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.getTextWidthsCompat
import com.farfarfun.funread.utils.splitNotBlank
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import java.util.LinkedList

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
            getTextChapter(book, bookChapter, displayTitle, bookContent)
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
        val starts = IntArray(textPage.lineSize) { i ->
            val line = textPage.lines[i]
            if (line.isParagraphEnd) line.pagePosition.inv() else line.pagePosition
        }
        val positions = linePositions(
            previous?.chapterPosition ?: 0,
            previous?.run { if (isParagraphEnd) charSize.inv() else charSize } ?: 0,
            previous?.paragraphNum ?: 0, starts
        )
        textPage.lines.forEachIndexed { index, line ->
            line.chapterPosition = positions[2 * index]
            line.paragraphNum = positions[2 * index + 1]
        }
        textPage.index = textPages.size
        textPage.chapterIndex = bookChapter.index
        textPage.chapterSize = chaptersSize
        textPage.title = displayTitle
        textPage.doublePage = doublePage
        textPage.paddingTop = paddingTop
        textPage.isCompleted = true
        textPage.textChapter = textChapter
        textPage.upLinesPosition()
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
    private suspend fun getTextChapter(
        book: Book,
        bookChapter: BookChapter,
        displayTitle: String,
        bookContent: BookContent,
    ) {
        val contents = bookContent.textList
        val imageStyle = book.getImageStyle()
        val isSingleImageStyle = imageStyle.equals(Book.imgStyleSingle, true)
        val isTextImageStyle = imageStyle.equals(Book.imgStyleText, true)

        if (titleMode != 2 || bookChapter.isVolume || contents.isEmpty()) {
            //标题非隐藏
            displayTitle.splitNotBlank("\n").forEach { text ->
                setTypeText(
                    book,
                    if (AppConfig.enableReview) text + ChapterProvider.reviewChar else text,
                    titlePaint,
                    titlePaintTextHeight,
                    titlePaintFontMetrics,
                    imageStyle,
                    isTitle = true,
                    emptyContent = contents.isEmpty(),
                    isVolumeTitle = bookChapter.isVolume
                )
                endParagraph()
            }
            durY += titleBottomSpacing

            // 如果是单图模式且当前页有内容，强制分页
            if (isSingleImageStyle && pendingTextPage.lines.isNotEmpty() && contents.isNotEmpty()) {
                prepareNextPageIfNeed()
            }
        }

        var pendingBreak = false
        contents.forEach { content ->
            currentCoroutineContext().ensureActive()
            if (isTextImageStyle) {
                //图片样式为文字嵌入类型
                val srcList = LinkedList<String>()
                val text = AppPattern.inlineImages(content, srcList, ChapterProvider.srcReplaceChar)
                setTypeText(
                    book,
                    text,
                    contentPaint,
                    contentPaintTextHeight,
                    contentPaintFontMetrics,
                    imageStyle,
                    srcList = srcList
                )
            } else {
                val parts = bodyParts(content, isSingleImageStyle, pendingBreak)
                pendingBreak = parts[0] != 0
                for (i in 1 until parts.size step 3) {
                    currentCoroutineContext().ensureActive()
                    val start = parts[i + 1]
                    val end = parts[i + 2]
                    when (BodyPart.entries[parts[i]]) {
                        BodyPart.BREAK -> prepareNextPageIfNeed()
                        BodyPart.IMAGE -> setTypeImage(
                            book, content.substring(start, end), contentPaintTextHeight, imageStyle
                        )
                        BodyPart.TEXT -> {
                            val text = content.substring(start, end)
                            val review = end == content.length && AppConfig.enableReview
                            setTypeText(
                                book, if (review) text + ChapterProvider.reviewChar else text,
                                contentPaint, contentPaintTextHeight, contentPaintFontMetrics,
                                imageStyle, isFirstLine = start == 0
                            )
                        }
                    }
                }
            }
            endParagraph()
        }
        if (pendingTextPage.lines.isEmpty() && textPages.isEmpty()) {
            // Keep a valid cursor for a chapter with neither a visible title nor a drawable row.
            setTypeText(book, " ", contentPaint, contentPaintTextHeight, contentPaintFontMetrics, imageStyle)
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
    private suspend fun setTypeImage(
        book: Book,
        src: String,
        textHeight: Float,
        imageStyle: String?,
    ) {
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
        durY += textHeight * paragraphSpacing / 10f
    }

    /**
     * 排版文字
     */
    @Suppress("DEPRECATION")
    private suspend fun setTypeText(
        book: Book,
        text: String,
        textPaint: TextPaint,
        textHeight: Float,
        fontMetrics: Paint.FontMetrics,
        imageStyle: String?,
        isTitle: Boolean = false,
        isFirstLine: Boolean = true,
        emptyContent: Boolean = false,
        isVolumeTitle: Boolean = false,
        srcList: LinkedList<String>? = null
    ) {
        val widthsArray = allocateFloatArray(text.length)
        textPaint.getTextWidthsCompat(text, widthsArray)
        val ends = if (useZhLayout) {
            val (words, widths) = measureTextSplit(text, widthsArray)
            val indentSize = if (isFirstLine) paragraphIndent.length else 0
            val chinese = if (isTitle) titleCharWidth else bodyCharWidth
            val lines = breakZhLines(words, widths, visibleWidth, chinese, indentSize)
            IntArray(lines.size / 2) { lines[it * 2] }
        } else {
            val layout = StaticLayout(text, textPaint, visibleWidth, Layout.Alignment.ALIGN_NORMAL, 0f, 0f, true)
            IntArray(layout.lineCount, layout::getLineEnd)
        }
        val plan = paragraphPlan(
            ends.size, textHeight, lineSpacingExtra, paragraphSpacing, visibleHeight, durY,
            titleTopSpacing, textPages.isEmpty(), pendingTextPage.lines.firstOrNull()?.lineTop ?: Float.NaN,
            isTitle, isMiddleTitle, isVolumeTitle, emptyContent,
            imageStyle?.uppercase() == Book.imgStyleSingle, isFirstLine, textFullJustify
        )
        if (plan.shift != 0f) {
            pendingTextPage.lines.forEach {
                it.lineTop -= plan.shift
                it.lineBase -= plan.shift
                it.lineBottom -= plan.shift
            }
        }
        durY = plan.start
        for (lineIndex in ends.indices) {
            val textLine = TextLine(isTitle = isTitle)
            if (plan.advance(lineIndex)) prepareNextPageIfNeed()
            val lineStart = if (lineIndex == 0) 0 else ends[lineIndex - 1]
            val lineEnd = ends[lineIndex]
            val lineText = text.substring(lineStart, lineEnd)
            val (words, widths) = measureTextSplit(lineText, widthsArray, lineStart)
            val geometry = lineGeometry(
                words, widths, plan.alignment(lineIndex), absStartX, visibleWidth,
                paragraphIndent.length, indentCharWidth, textPaint.textSize
            )
            textLine.text = lineText
            textLine.startX = geometry[0]
            textLine.indentWidth = geometry[1]
            textLine.indentSize = geometry[2].toInt()
            textLine.wordSpacing = geometry[3]
            textLine.extraLetterSpacing = geometry[4]
            textLine.extraLetterSpacingOffsetX = geometry[5]
            textLine.exceed = geometry[6] != 0f
            for (i in 0 until (geometry.size - 7) / 2) {
                val char = if (i < textLine.indentSize) ChapterProvider.indentChar else words[i]
                val start = geometry[7 + 2 * i]
                val end = geometry[8 + 2 * i]
                if (srcList != null && char == ChapterProvider.srcReplaceChar) {
                    val src = srcList.removeFirst()
                    ImageProvider.cacheImage(book, src, ReadBook.bookSource)
                    textLine.addColumn(ImageColumn(start, end, src))
                } else {
                    textLine.addColumn(TextColumn(start, end, char))
                }
            }
            if (doublePage) {
                textLine.isLeftLine = absStartX < viewWidth / 2
            }
            textLine.pagePosition = stringBuilder.length
            stringBuilder.append(lineText)
            textLine.upTopBottom(durY, textHeight, fontMetrics)
            val textPage = pendingTextPage
            textPage.addLine(textLine)
            durY = plan.after(lineIndex)
            if (textPage.height < durY) {
                textPage.height = durY
            }
        }
        durY = plan.end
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

    private fun measureTextSplit(
        text: String,
        widthsArray: FloatArray,
        start: Int = 0
    ): Pair<ArrayList<String>, ArrayList<Float>> {
        return measuredClusters(text, widthsArray, start, splitJoiners = true)
    }

}
