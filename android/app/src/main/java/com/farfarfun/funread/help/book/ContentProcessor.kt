package com.farfarfun.funread.help.book

import android.os.Build
import com.farfarfun.funread.api.ContentRules
import com.farfarfun.funread.api.applyToReading
import com.farfarfun.funread.api.titleMarkerBook
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.AppPattern.spaceRegex
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.utils.ChineseUtils
import com.farfarfun.funread.utils.escapeRegex
import com.farfarfun.funread.utils.toastOnUi
import splitties.init.appCtx
import java.lang.ref.WeakReference
import java.util.regex.Pattern

class ContentProcessor private constructor(
    private val bookName: String,
    private val bookOrigin: String
) {

    companion object {
        private val processors = hashMapOf<Pair<String, String>, WeakReference<ContentProcessor>>()
        private val isAndroid8 = Build.VERSION.SDK_INT in 26..27

        fun get(book: Book) = get(book.name, book.origin)

        fun get(bookName: String, bookOrigin: String): ContentProcessor {
            val key = bookName to bookOrigin
            synchronized(processors) { processors[key]?.get()?.let { return it } }
            // Database and chapter-file locks may already be held by other callers.
            val loaded = ContentProcessor(bookName, bookOrigin)
            return synchronized(processors) {
                processors[key]?.get() ?: loaded.also {
                    if (processors.size >= 64) processors.entries.removeAll { entry -> entry.value.get() == null }
                    processors[key] = WeakReference(it)
                }
            }
        }

        fun upReplaceRules() = ContentRules.invalidate()
    }

    @Volatile private var rules = ContentRules.load(bookName, bookOrigin)
    val removeSameTitleCache = java.util.Collections.newSetFromMap(java.util.concurrent.ConcurrentHashMap<String, Boolean>())

    init {
        titleMarkerBook(bookName, bookOrigin)?.let(::upRemoveSameTitle)
    }

    fun upReplaceRules() {
        rules = ContentRules.load(bookName, bookOrigin)
    }

    private fun currentRules(): ContentRules {
        val snapshot = rules
        if (!snapshot.stale) return snapshot
        return ContentRules.load(bookName, bookOrigin).also { rules = it }
    }

    internal fun upRemoveSameTitle(book: Book) {
        removeSameTitleCache.clear()
        val files = BookHelp.getChapterFiles(book).filter {
            it.endsWith("nr")
        }
        removeSameTitleCache.addAll(files)
    }

    fun getTitleReplaceRules(): List<ReplaceRule> {
        return currentRules().titles
    }

    @Suppress("MemberVisibilityCanBePrivate")
    fun getContentReplaceRules(): List<ReplaceRule> {
        return currentRules().content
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
        val snapshot = currentRules()
        var mContent = content
        var sameTitleRemoved = false
        var effectiveReplaceRules: ArrayList<ReplaceRule>? = null
        if (content != "null") {
            //去除重复标题
            val fileName = chapter.getFileName("nr")
            if (!removeSameTitleCache.contains(fileName)) try {
                var end = duplicateTitleEnd(mContent, book.name, chapter.title, flexible = true)
                if (end < 0 && useReplace && book.getUseReplaceRule()) {
                    val display = chapter.getDisplayTitle(snapshot.titles, chineseConvert = false)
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
                mContent = snapshot.content.applyToReading(normalizeRuleLines(mContent),
                    title = false, effective = effectiveReplaceRules)
            }
        }
        if (includeTitle) {
            //重新添加标题
            mContent = chapter.getDisplayTitle(
                snapshot.titles,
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

internal fun platformTitleEnd(text: String, book: String, title: String, flexible: Boolean): Int {
    val pattern = if (flexible) title.escapeRegex().replace(spaceRegex, "\\\\s*") else Pattern.quote(title)
    val matcher = Pattern.compile("^(\\s|\\p{P}|" + Pattern.quote(book) + ")*" + pattern + "(\\s)*").matcher(text)
    return if (matcher.find()) matcher.end() else -1
}
