package com.farfarfun.funread.model.localBook

import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.api.activeTextRules
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.exception.EmptyFileException
import com.farfarfun.funread.help.book.isLocalModified
import com.farfarfun.funread.utils.EncodingDetect
import com.farfarfun.funread.utils.MD5Utils
import com.farfarfun.funread.utils.StringUtils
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

// Java Pattern positions are UTF-16 offsets. Keep the selected charset's byte lengths separately.
internal fun headingMatches(
    block: String, charset: Charset, pattern: Pattern, titles: MutableList<String>, intro: StringBuilder
): IntArray {
    val matcher = pattern.matcher(block)
    var spans = IntArray(66)
    var used = 0
    var cursor = 0
    var content = 0
    fun body(to: Int): Int {
        if (titles.isEmpty() && intro.length < 500) {
            intro.append(block, content, min(to, content + 500 - intro.length))
        }
        return if ((content until to).any { !block[it].isWhitespace() }) 1 else 0
    }
    spans[used++] = block.length
    while (matcher.find()) {
        if (used + 4 >= spans.size) spans = spans.copyOf(spans.size * 2)
        val start = matcher.start()
        val title = matcher.group()
        spans[used++] = body(start)
        spans[used++] = start
        spans[used++] = block.substring(cursor, start).toByteArray(charset).size
        spans[used++] = title.toByteArray(charset).size
        titles.add(title)
        cursor = start
        content = matcher.end()
    }
    spans[used++] = body(block.length)
    return spans.copyOf(used)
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

    private fun analyze(pattern: Pattern): Pair<ArrayList<BookChapter>, Int> {
        if (pattern.pattern().isEmpty()) return analyze()
        val titles = ArrayList<String>()
        val intro = StringBuilder()
        val plan = LocalBook.getBookInputStream(book).use { input ->
            checkNotNull(NativeCore.matchedChapters(input, book.getSplitLongChapter()) { bytes ->
                headingMatches(String(bytes, charset), charset, pattern, titles, intro)
            }) { "无效的章节范围" }
        }
        if (plan[1] != 0L) {
            book.intro = intro.toString()
            titles.add(0, "前言")
        }
        val toc = ArrayList<BookChapter>(titles.size)
        titles.forEachIndexed { index, title ->
            val at = 2 + index * 5
            val start = plan[at]
            val end = plan[at + 1]
            val words = plan[at + 2].coerceAtMost(Int.MAX_VALUE.toLong()).toInt()
            val splitStart = plan[at + 4]
            toc.add(BookChapter(title = title, start = start, end = if (splitStart < 0) end else start,
                wordCount = StringUtils.wordCountFormat(words), isVolume = plan[at + 3] != 0L))
            if (splitStart >= 0) {
                val (parts, _) = analyze(splitStart, end)
                parts.forEachIndexed { number, part -> part.title = "$title(${number + 1})" }
                toc.addAll(parts)
            }
        }
        return toc to plan[0].coerceAtMost(Int.MAX_VALUE.toLong()).toInt()
    }

    private fun analyze(fileStart: Long = 0L, fileEnd: Long = Long.MAX_VALUE): Pair<ArrayList<BookChapter>, Int> {
        val rows = LocalBook.getBookInputStream(book).use { input ->
            input.seekTextBytes(fileStart)
            checkNotNull(NativeCore.textChapters(input, fileStart, fileEnd, charset == Charsets.UTF_8) { bytes ->
                String(bytes, charset).length
            }) { "无效的章节范围" }
        }
        var total = 0
        val chapters = ArrayList<BookChapter>(rows.size / 5)
        for (i in rows.indices step 5) {
            val words = rows[i + 4].toInt()
            total += words
            chapters.add(BookChapter(title = "第${rows[i]}章(${rows[i + 1]})",
                start = rows[i + 2], end = rows[i + 3], wordCount = StringUtils.wordCountFormat(words)))
        }
        return chapters to total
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
