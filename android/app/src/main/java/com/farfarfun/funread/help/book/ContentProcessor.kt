package com.farfarfun.funread.help.book

import android.os.Build
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.AppPattern.spaceRegex
import com.farfarfun.funread.constant.AppPattern.unicodeSpaces
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.exception.RegexTimeoutException
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.ChineseUtils
import com.farfarfun.funread.utils.escapeRegex
import com.farfarfun.funread.utils.replace
import com.farfarfun.funread.utils.stackTraceStr
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.CancellationException
import splitties.init.appCtx
import java.lang.ref.WeakReference
import java.util.concurrent.CopyOnWriteArrayList
import java.util.regex.Pattern

class ContentProcessor private constructor(
    private val bookName: String,
    private val bookOrigin: String
) {

    companion object {
        private val processors = hashMapOf<String, WeakReference<ContentProcessor>>()
        private val isAndroid8 = Build.VERSION.SDK_INT in 26..27

        fun get(book: Book) = get(book.name, book.origin)

        fun get(bookName: String, bookOrigin: String): ContentProcessor {
            val processorWr = processors[bookName + bookOrigin]
            var processor: ContentProcessor? = processorWr?.get()
            if (processor == null) {
                processor = ContentProcessor(bookName, bookOrigin)
                processors[bookName + bookOrigin] = WeakReference(processor)
            }
            return processor
        }

        fun upReplaceRules() {
            processors.forEach {
                it.value.get()?.upReplaceRules()
            }
        }

    }

    private val titleReplaceRules = CopyOnWriteArrayList<ReplaceRule>()
    private val contentReplaceRules = CopyOnWriteArrayList<ReplaceRule>()
    val removeSameTitleCache = hashSetOf<String>()

    init {
        upReplaceRules()
        upRemoveSameTitle()
    }

    fun upReplaceRules() {
        titleReplaceRules.run {
            clear()
            addAll(appDb.replaceRuleDao.findEnabledByTitleScope(bookName, bookOrigin))
        }
        contentReplaceRules.run {
            clear()
            addAll(appDb.replaceRuleDao.findEnabledByContentScope(bookName, bookOrigin))
        }
    }

    private fun upRemoveSameTitle() {
        val book = appDb.bookDao.getBookByOrigin(bookName, bookOrigin) ?: return
        removeSameTitleCache.clear()
        val files = BookHelp.getChapterFiles(book).filter {
            it.endsWith("nr")
        }
        removeSameTitleCache.addAll(files)
    }

    fun getTitleReplaceRules(): List<ReplaceRule> {
        return titleReplaceRules
    }

    @Suppress("MemberVisibilityCanBePrivate")
    fun getContentReplaceRules(): List<ReplaceRule> {
        return contentReplaceRules
    }

    fun getContent(
        book: Book,
        chapter: BookChapter,
        content: String,
        includeTitle: Boolean = true,
        useReplace: Boolean = true,
        chineseConvert: Boolean = true,
        reSegment: Boolean = true
    ): BookContent {
        var mContent = content
        var sameTitleRemoved = false
        var effectiveReplaceRules: ArrayList<ReplaceRule>? = null
        if (content != "null") {
            //去除重复标题
            val fileName = chapter.getFileName("nr")
            if (!removeSameTitleCache.contains(fileName)) try {
                var end = duplicateTitleEnd(mContent, book.name, chapter.title, flexible = true)
                if (end < 0 && useReplace && book.getUseReplaceRule()) {
                    val display = chapter.getDisplayTitle(titleReplaceRules, chineseConvert = false)
                    end = duplicateTitleEnd(mContent, book.name, display, flexible = false)
                }
                if (end >= 0) {
                    mContent = mContent.substring(end)
                    sameTitleRemoved = true
                }
            } catch (e: Exception) {
                AppLog.put("去除重复标题出错\n${e.localizedMessage}", e)
            }
            if (reSegment && book.getReSegment()) {
                //重新分段
                mContent = ContentHelp.reSegment(mContent, chapter.title)
            }
            if (chineseConvert) {
                //简繁转换
                try {
                    when (AppConfig.chineseConverterType) {
                        1 -> mContent = ChineseUtils.t2s(mContent)
                        2 -> mContent = ChineseUtils.s2t(mContent)
                    }
                } catch (_: Exception) {
                    appCtx.toastOnUi("简繁转换出错")
                }
            }
            if (useReplace && book.getUseReplaceRule()) {
                //替换
                effectiveReplaceRules = arrayListOf()
                mContent = normalizeRuleLines(mContent)
                getContentReplaceRules().forEach { item ->
                    if (item.pattern.isEmpty()) {
                        return@forEach
                    }
                    try {
                        val tmp = if (item.isRegex) {
                            mContent.replace(
                                item.regex,
                                item.replacement,
                                item.getValidTimeoutMillisecond()
                            )
                        } else {
                            item.replaceLiteral(mContent)
                        }
                        if (mContent != tmp) {
                            effectiveReplaceRules.add(item)
                            mContent = tmp
                        }
                    } catch (e: RegexTimeoutException) {
                        item.isEnabled = false
                        appDb.replaceRuleDao.update(item)
                        mContent = item.name + e.stackTraceStr
                    } catch (_: CancellationException) {
                    } catch (e: Exception) {
                        AppLog.put("替换净化: 规则 ${item.name}替换出错.\n${mContent}", e)
                        appCtx.toastOnUi("替换净化: 规则 ${item.name}替换出错")
                    }
                }
            }
        }
        if (includeTitle) {
            //重新添加标题
            mContent = chapter.getDisplayTitle(
                getTitleReplaceRules(),
                useReplace = useReplace && book.getUseReplaceRule()
            ) + "\n" + mContent
        }
        if (isAndroid8) {
            mContent = mContent.replace('\u00A0', ' ')
        }
        val contents = contentParagraphs(mContent, includeTitle, ReadBookConfig.paragraphIndent)
        return BookContent(sameTitleRemoved, contents, effectiveReplaceRules)
    }
}

internal fun duplicateTitleEnd(text: String, book: String, title: String, flexible: Boolean): Int {
    if (NativeCore.available) {
        val end = NativeCore.titleEnd(
            text.toCharArray(), book.toCharArray(), title.toCharArray(), flexible, unicodeSpaces
        )
        if (end != -2) return end
    }
    val pattern = if (flexible) title.escapeRegex().replace(spaceRegex, "\\\\s*") else Pattern.quote(title)
    val matcher = Pattern.compile("^(\\s|\\p{P}|" + Pattern.quote(book) + ")*" + pattern + "(\\s)*").matcher(text)
    return if (matcher.find()) matcher.end() else -1
}

internal fun normalizeRuleLines(text: String): String {
    if (NativeCore.available) {
        NativeCore.contentRanges(text.toCharArray(), true)?.let { offsets ->
            return buildString(text.length) {
                for (i in offsets.indices step 2) {
                    if (i > 0) append('\n')
                    append(text, offsets[i], offsets[i + 1])
                }
            }
        }
    }
    return text.lines().joinToString("\n") { it.trim() }
}

internal fun contentParagraphs(text: String, includeTitle: Boolean, indent: String): ArrayList<String> {
    val contents = arrayListOf<String>()
    fun add(paragraph: String) {
        if (paragraph.isNotEmpty()) {
            contents.add(if (contents.isEmpty() && includeTitle) paragraph else indent + paragraph)
        }
    }
    if (NativeCore.available) {
        NativeCore.contentRanges(text.toCharArray(), false)?.let { offsets ->
            for (i in offsets.indices step 2) add(text.substring(offsets[i], offsets[i + 1]))
            return contents
        }
    }
    text.split("\n").forEach { add(it.trim { c -> c.code <= 0x20 || c == '　' }) }
    return contents
}
