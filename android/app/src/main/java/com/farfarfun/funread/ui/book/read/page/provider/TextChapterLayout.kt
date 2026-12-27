package com.farfarfun.funread.ui.book.read.page.provider

import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.os.Build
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
import com.farfarfun.funread.ui.book.read.page.entities.TextPage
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

    private val paragraphIndent = ReadBookConfig.config.paragraphIndent
    private val titleMode = ReadBookConfig.config.titleMode
    private val useZhLayout = ReadBookConfig.useZhLayout
    private val isMiddleTitle = titleMode == 1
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

            var pending: Array<String>? = null

            override fun loadImages(sources: Array<String>) {
                pending = sources
            }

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

            override fun page(text: String, images: Array<String>, data: IntArray, offsets: IntArray) {
                context.ensureActive()
                onPageCompleted(TextPage(text = text).load(data, offsets, images))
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
                check(NativeCore.layoutBlock(id, content.toCharArray(), null, host))
                host.pending?.let { sources ->
                    host.pending = null
                    val sizes = imageSizes(sources)
                    context.ensureActive()
                    check(NativeCore.layoutBlock(id, null, sizes, host))
                }
            }
            context.ensureActive()
            check(NativeCore.layoutBlock(id, null, null, host))
        } finally {
            NativeCore.closeDocument(id, null)
        }
        onCompleted()
    }

    private suspend fun imageSizes(sources: Array<String>): IntArray {
        if (inlineImage) {
            for (src in sources) ImageProvider.cacheImage(book, src, ReadBook.bookSource)
            return IntArray(0)
        }
        val sizes = IntArray(sources.size * 2)
        for ((i, src) in sources.withIndex()) {
            val size = ImageProvider.getImageSize(book, src, ReadBook.bookSource)
            sizes[i * 2] = size.width
            sizes[i * 2 + 1] = size.height
        }
        return sizes
    }
}
