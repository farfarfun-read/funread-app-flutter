package com.farfarfun.funread.model.localBook

import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.api.activeTextRules
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.exception.EmptyFileException
import com.farfarfun.funread.help.book.isLocalModified
import com.farfarfun.funread.utils.EncodingDetect
import com.farfarfun.funread.utils.MD5Utils
import com.farfarfun.funread.utils.StringUtils
import com.farfarfun.funread.utils.Utf8BomUtils
import java.io.EOFException
import java.io.FileNotFoundException
import java.io.InputStream
import java.nio.charset.Charset
import java.util.regex.Pattern
import java.util.regex.PatternSyntaxException
import kotlin.math.min

// A document provider can return partial reads, a zero skip, or available() == 0 before EOF.
internal fun InputStream.readTextBytes(buffer: ByteArray, start: Int, count: Int): Int {
    var offset = start
    while (offset < start + count) {
        val size = read(buffer, offset, start + count - offset)
        if (size < 0) break
        if (size == 0) {
            val next = read()
            if (next < 0) break
            buffer[offset++] = next.toByte()
        } else offset += size
    }
    return offset - start
}

internal fun InputStream.seekTextBytes(position: Long) {
    var remaining = position
    while (remaining > 0) {
        val skipped = skip(remaining)
        if (skipped > 0) remaining -= skipped
        else {
            if (read() < 0) throw EOFException("未找到章节起点")
            remaining--
        }
    }
}

class TextFile(private var book: Book) {

    @Suppress("ConstPropertyName")
    companion object {
        private const val txtBufferSize = 8 * 1024 * 1024
        private var textFile: TextFile? = null

        @Synchronized
        private fun getTextFile(book: Book): TextFile {
            if (textFile?.book?.bookUrl != book.bookUrl || textFile?.revision != book.latestChapterTime ||
                textFile?.charset != book.fileCharset() || book.isLocalModified()) {
                textFile = TextFile(book)
                return textFile!!
            }
            textFile?.book = book
            return textFile!!
        }

        // An in-flight or failed reparse must not replace the active reader's decoder or byte buffer.
        @JvmOverloads
        @Throws(FileNotFoundException::class)
        fun getChapterList(book: Book, detectChanges: Boolean = true): ArrayList<BookChapter> =
            TextFile(book).getChapterList(detectChanges)

        @Synchronized
        @Throws(FileNotFoundException::class)
        fun getContent(book: Book, bookChapter: BookChapter): String {
            return getTextFile(book).getContent(bookChapter)
        }

        @Synchronized
        fun clear() {
            textFile = null
        }

    }

    private val blank: Byte = 0x0a

    //默认从文件中获取数据的长度
    private val bufferSize = 512000

    private var charset: Charset = book.fileCharset()
    private val revision = book.latestChapterTime

    private var txtBuffer: ByteArray? = null
    private var bufferStart = -1L
    private var bufferEnd = -1L

    /**
     * 获取目录
     */
    @Throws(FileNotFoundException::class, SecurityException::class, EmptyFileException::class)
    @JvmOverloads
    fun getChapterList(detectChanges: Boolean = true): ArrayList<BookChapter> {
        val modified = detectChanges && book.isLocalModified()
        if (book.charset == null || book.tocUrl.isBlank() || modified) {
            LocalBook.getBookInputStream(book).use { bis ->
                val buffer = ByteArray(bufferSize)
                val length = bis.readTextBytes(buffer, 0, buffer.size)
                if (length == 0) throw EmptyFileException("Unexpected Empty Txt File")
                if (book.charset.isNullOrBlank() || modified) {
                    book.charset = EncodingDetect.getEncode(buffer.copyOf(length))
                }
                charset = book.fileCharset()
                if (book.tocUrl.isBlank() || modified) {
                    val blockContent = String(buffer, 0, length, charset)
                    book.tocUrl = getTocRule(blockContent)?.pattern() ?: ""
                }
            }
        }
        val (toc, wordCount) = analyze(book.tocUrl.toPattern(Pattern.MULTILINE))
        book.wordCount = StringUtils.wordCountFormat(wordCount)
        toc.forEachIndexed { index, bookChapter ->
            bookChapter.index = index
            bookChapter.bookUrl = book.bookUrl
            bookChapter.url = MD5Utils.md5Encode16(book.originName + index + bookChapter.title)
        }
        return toc
    }

    fun getContent(chapter: BookChapter): String {
        val start = checkNotNull(chapter.start)
        val end = checkNotNull(chapter.end)
        require(start >= 0 && end >= start && end - start <= Int.MAX_VALUE) { "无效的章节范围" }
        if (start == end) return ""
        val count = (end - start).toInt()
        if (txtBuffer == null || start < bufferStart || end > bufferEnd) {
            LocalBook.getBookInputStream(book).use { input ->
                val aligned = start / txtBufferSize * txtBufferSize
                val base = if (end - aligned <= txtBufferSize) aligned else start
                input.seekTextBytes(base)
                val needed = (end - base).toInt()
                val buffer = ByteArray(maxOf(needed, min(txtBufferSize, input.available())))
                val loaded = input.readTextBytes(buffer, 0, buffer.size)
                if (loaded < needed) throw EOFException("章节内容不完整，请重新加载目录")
                if (count > txtBufferSize) return textBody(String(buffer, 0, count, charset), chapter.title)
                txtBuffer = buffer
                bufferStart = base
                bufferEnd = base + loaded
            }
        }
        return textBody(String(checkNotNull(txtBuffer), (start - bufferStart).toInt(), count, charset), chapter.title)
    }

    private class Heading(
        val title: String, val offset: Long, val position: Long, val titleBytes: Int, var blank: Boolean = true
    )

    // Java Pattern and the selected charset determine the offsets. Plan the chapter boundaries
    // once after scanning, so a heading split across two blocks never resets the preceding chapter.
    private fun analyze(pattern: Pattern?): Pair<ArrayList<BookChapter>, Int> {
        if (pattern == null || pattern.pattern().isEmpty()) return analyze()
        val headings = arrayListOf<Heading>()
        val intro = StringBuilder()
        var preface = false
        var position = 0L
        var offset = 0L
        fun body(block: String, from: Int, to: Int) {
            val heading = headings.lastOrNull()
            if (heading?.blank == false || from >= to) return
            if (heading == null && intro.length < 500) intro.append(block, from, min(to, from + 500 - intro.length))
            if ((from until to).any { !block[it].isWhitespace() }) {
                if (heading == null) preface = true else heading.blank = false
            }
        }
        LocalBook.getBookInputStream(book).use { input ->
            val buffer = ByteArray(bufferSize)
            var prefix = input.readTextBytes(buffer, 0, 3)
            if (prefix == 3 && Utf8BomUtils.hasBom(buffer)) {
                offset = 3
                prefix = 0
            }
            val first = offset
            while (true) {
                val length = prefix + input.readTextBytes(buffer, prefix, buffer.size - prefix)
                if (length == 0) break
                val end = if (length == buffer.size) buffer.indexOfLast { it == blank }.takeIf { it > 0 } ?: length
                    else length
                val block = String(buffer, 0, end, charset)
                val matcher = pattern.matcher(block)
                var cursor = 0
                var content = 0
                var bytes = offset
                while (matcher.find()) {
                    val start = matcher.start()
                    body(block, content, start)
                    if (headings.isEmpty() && preface) {
                        book.intro = intro.toString()
                        headings.add(Heading("前言", first, 0L, 0, false))
                    }
                    bytes += block.substring(cursor, start).toByteArray(charset).size
                    val title = matcher.group()
                    headings.add(Heading(title, bytes, position + start, title.toByteArray(charset).size))
                    cursor = start
                    content = matcher.end()
                }
                body(block, content, block.length)
                offset += end
                position += block.length
                prefix = length - end
                if (prefix > 0) buffer.copyInto(buffer, 0, end, length)
            }
        }
        val points = LongArray(headings.size * 4)
        headings.forEachIndexed { index, heading ->
            val at = index * 4
            points[at] = heading.offset
            points[at + 1] = heading.position
            points[at + 2] = heading.titleBytes.toLong()
            points[at + 3] = if (heading.blank) 1L else 0L
        }
        val plan = textHeadingPlan(points, offset, position, book.getSplitLongChapter())
        val toc = ArrayList<BookChapter>(headings.size)
        headings.forEachIndexed { index, heading ->
            val at = index * 5
            val start = plan[at]
            val end = plan[at + 1]
            val words = plan[at + 2].coerceAtMost(Int.MAX_VALUE.toLong()).toInt()
            val splitStart = plan[at + 4]
            toc.add(BookChapter(title = heading.title, start = start, end = if (splitStart < 0) end else start,
                wordCount = StringUtils.wordCountFormat(words), isVolume = plan[at + 3] != 0L))
            if (splitStart >= 0) {
                val (parts, _) = analyze(splitStart, end)
                parts.forEachIndexed { number, part -> part.title = "${heading.title}(${number + 1})" }
                toc.addAll(parts)
            }
        }
        return toc to position.coerceAtMost(Int.MAX_VALUE.toLong()).toInt()
    }

    /**
     * 无规则拆分目录
     */
    private fun analyze(
        fileStart: Long = 0L, fileEnd: Long = Long.MAX_VALUE
    ): Pair<ArrayList<BookChapter>, Int> {
        val toc = arrayListOf<BookChapter>()
        var bookWordCount = 0
        LocalBook.getBookInputStream(book).use { bis ->
            //block的个数
            var blockPos = 0
            //加载章节
            var curOffset: Long = 0
            var chapterPos = 0
            //读取的长度
            var length = 0
            var lastChapterWordCount = 0
            val buffer = ByteArray(bufferSize)
            var bufferStart: Int
            if (fileStart == 0L) {
                bufferStart = bis.readTextBytes(buffer, 0, min(fileEnd, 3L).toInt())
                if (bufferStart == 3 && Utf8BomUtils.hasBom(buffer)) {
                    bufferStart = 0
                    curOffset = 3
                }
            } else {
                bis.seekTextBytes(fileStart)
                curOffset = fileStart
                bufferStart = 0
            }
            //获取文件中的数据到buffer，直到没有数据为止
            while (fileEnd - curOffset - bufferStart > 0 && bis.readTextBytes(
                    buffer, bufferStart, min(
                        (bufferSize - bufferStart).toLong(), fileEnd - curOffset - bufferStart
                    ).toInt()
                ).also { length = it } > 0
            ) {
                blockPos++
                //章节在buffer的偏移量
                var chapterOffset = 0
                //当前剩余可分配的长度
                length += bufferStart
                chapterPos = 0
                for (end in chapterEnds(buffer, length)) {
                    chapterPos++
                    val content = String(buffer, chapterOffset, end - chapterOffset, charset)
                    bookWordCount += content.length
                    lastChapterWordCount = content.length
                    val chapter = BookChapter()
                    chapter.title = "第${blockPos}章($chapterPos)"
                    chapter.start = toc.lastOrNull()?.end ?: curOffset
                    chapter.end = chapter.start!! + end - chapterOffset
                    chapter.wordCount = StringUtils.wordCountFormat(content.length)
                    toc.add(chapter)
                    chapterOffset = end
                }
                if (chapterOffset < length) {
                    chapterPos++
                    buffer.copyInto(buffer, 0, chapterOffset, length)
                }
                bufferStart = length - chapterOffset
                curOffset += chapterOffset.toLong()
            }
            //设置结尾章节
            val content = String(buffer, 0, bufferStart, charset)
            bookWordCount += content.length
            if (bufferStart > 100 || toc.isEmpty()) {
                val chapter = BookChapter()
                chapter.title = "第${blockPos}章(${chapterPos})"
                chapter.start = toc.lastOrNull()?.end ?: curOffset
                chapter.end = chapter.start!! + bufferStart
                chapter.wordCount = StringUtils.wordCountFormat(content.length)
                toc.add(chapter)
            } else {
                val wordCount = lastChapterWordCount + content.length
                toc.lastOrNull()?.let {
                    it.end = it.end!! + bufferStart
                    it.wordCount = StringUtils.wordCountFormat(wordCount)
                }
            }
        }
        return toc to bookWordCount
    }

    /**
     * 获取合适的目录规则
     */
    private fun getTocRule(content: String): Pattern? {
        val rules = activeTextRules().asReversed()
        var maxNum = 1
        var tocPattern: Pattern? = null
        val ranges = IntArray(512)
        for (tocRule in rules) {
            val pattern = try {
                tocRule.rule.toPattern(Pattern.MULTILINE)
            } catch (e: PatternSyntaxException) {
                AppLog.put("TXT目录规则正则语法错误:${tocRule.name}\n$e", e)
                continue
            }
            val matcher = pattern.matcher(content)
            var used = 0
            var last = 0
            var num = 0
            fun flush() {
                val result = textRuleHits(ranges, used, last)
                num += result[0]
                last = result[1]
                used = 0
            }
            while (matcher.find()) {
                ranges[used++] = matcher.start()
                ranges[used++] = matcher.end()
                if (used == ranges.size) flush()
            }
            if (used > 0) flush()
            if (num >= maxNum) {
                maxNum = num
                tocPattern = pattern
            }
        }
        return tocPattern
    }
}
