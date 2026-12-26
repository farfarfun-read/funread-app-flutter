package com.farfarfun.funread.help.book

import com.farfarfun.funread.api.originalChineseNumber
import java.util.regex.Pattern

internal fun originalHalfWidth(input: String) = buildString {
    for (c in input) append(when (c) {
        '\u3000' -> ' '
        in '\uFF01'..'\uFF5E' -> c - 65248
        else -> c
    })
}

// Original regexes run independently of the native title and Chinese numeral parsers.
internal class OriginalChapterTitles(unicode: Boolean = false) {
    private val flags = if (unicode) "(?U)" else ""
    private val chapterNamePattern1 by lazy {
        Pattern.compile(
            "${flags}.*?第([\\d零〇一二两三四五六七八九十百千万壹贰叁肆伍陆柒捌玖拾佰仟]+)[章节篇回集话]"
        )
    }

    @Suppress("RegExpSimplifiable")
    private val chapterNamePattern2 by lazy {
        Pattern.compile(
            "${flags}^(?:[\\d零〇一二两三四五六七八九十百千万壹贰叁肆伍陆柒捌玖拾佰仟]+[,:、])*([\\d零〇一二两三四五六七八九十百千万壹贰叁肆伍陆柒捌玖拾佰仟]+)(?:[,:、]|\\.[^\\d])"
        )
    }

    private val chapterSpaces by lazy {
        return@lazy "${flags}\\s".toRegex()
    }

    fun number(chapterName: String?): Int {
        chapterName ?: return -1
        val chapterName1 = originalHalfWidth(chapterName).replace(chapterSpaces, "")
        val digits = (chapterNamePattern1.matcher(chapterName1).takeIf { it.find() }
            ?: chapterNamePattern2.matcher(chapterName1).takeIf { it.find() })?.group(1) ?: return -1
        return runCatching { Integer.parseInt(digits) }.getOrElse { originalChineseNumber(digits) }
    }

    private val regexOther by lazy {
        // 所有非字母数字中日韩文字 CJK区+扩展A-F区
        @Suppress("RegExpDuplicateCharacterInClass")
        return@lazy "${flags}[^\\w\\u4E00-\\u9FEF〇\\u3400-\\u4DBF\\u20000-\\u2A6DF\\u2A700-\\u2EBEF]".toRegex()
    }

    @Suppress("RegExpUnnecessaryNonCapturingGroup", "RegExpSimplifiable")
    private val regexB by lazy {
        //章节序号，排除处于结尾的状况，避免将章节名替换为空字串
        return@lazy "${flags}^.*?第(?:[\\d零〇一二两三四五六七八九十百千万壹贰叁肆伍陆柒捌玖拾佰仟]+)[章节篇回集话](?!$)|^(?:[\\d零〇一二两三四五六七八九十百千万壹贰叁肆伍陆柒捌玖拾佰仟]+[,:、])*(?:[\\d零〇一二两三四五六七八九十百千万壹贰叁肆伍陆柒捌玖拾佰仟]+)(?:[,:、](?!$)|\\.(?=[^\\d]))".toRegex()
    }

    private val regexC by lazy {
        //前后附加内容，整个章节名都在括号中时只剔除首尾括号，避免将章节名替换为空字串
        return@lazy "${flags}(?!^)(?:[〖【《〔\\[{(][^〖【《〔\\[{()〕》】〗\\]}]+)?[)〕》】〗\\]}]$|^[〖【《〔\\[{(](?:[^〖【《〔\\[{()〕》】〗\\]}]+[〕》】〗\\]})])?(?!$)".toRegex()
    }

    fun name(chapterName: String?): String {
        return if (chapterName == null) "" else originalHalfWidth(chapterName)
            .replace(chapterSpaces, "")
            .replace(regexB, "")
            .replace(regexC, "")
            .replace(regexOther, "")
    }
}
