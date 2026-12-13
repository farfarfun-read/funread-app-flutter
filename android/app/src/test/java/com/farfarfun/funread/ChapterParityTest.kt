package com.farfarfun.funread

import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.book.ChapterMatcher
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.StringUtils
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Test

class ChapterParityTest {
    @Before
    fun requireNative() {
        if (System.getenv("REQUIRE_RUST_RULES") == "1") assertTrue(NativeCore.available)
        assumeTrue(NativeCore.available)
    }

    @Test
    fun chineseNumberFormsAndOverflow() {
        val parts = listOf(
            "", "零", "〇", "一", "贰", "两", "三", "叁肆伍", "陆柒捌玖",
            "十", "拾", "佰", "千", "万", "亿", "一千二", "百零一", "仟",
            "一亿零三万", "九".repeat(32), "😀", "９", "-1", "2十", "万亿"
        )
        for (a in parts) for (b in parts) for (c in listOf("", "二", "亿")) {
            val text = a + b + c
            assertEquals(text, StringUtils.originalChineseNumber(text), StringUtils.chineseNumToInt(text))
        }
    }

    @Test
    fun matchingAfterSourceChanges() {
        val titles = listOf(
            "", "卷一", "第二章 风雪", "第2章 出发", "第三回 雪风", "4.标题",
            "5、正文", "【第六章】 😀", "第０章", "第十话 ａｂｃ", "abc",
            "第十二集 终章（附录）", "壹拾叁、下一篇", "序", "第两百章", "旧章",
            "abcdefghijklmnopqrstuvwxy"
        )
        val toc = titles.map { BookChapter(title = it) }
        val oldTitles = titles + listOf(null, "第十一章", "第1章 风雪", "abcdefghijklmnopqrstuvwx")
        for (list in listOf(toc, toc.reversed(), toc + toc, emptyList())) {
            for (title in oldTitles) for (index in listOf(0, 1, 9, 20, 100)) {
                for (size in listOf(0, 1, 17, 100)) {
                    val original = ChapterMatcher.getDurChapter(index, title, list, size, false)
                    val native = ChapterMatcher.getDurChapter(index, title, list, size, true)
                    assertEquals("$index $title $size, ${list.size}", original, native)
                }
            }
        }
    }
}
