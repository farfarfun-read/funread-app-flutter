package com.farfarfun.funread

import com.farfarfun.funread.utils.StringUtils.wordCountFormat
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.text.DecimalFormat
import java.util.Locale
import java.util.concurrent.Executors

class WordCountTest {
    private fun original(words: Int): String = when {
        words <= 0 -> ""
        words <= 10000 -> words.toString() + "字"
        else -> DecimalFormat("#.#").format(words * 1.0f / 10000f.toDouble()) + "万字"
    }

    @Test
    fun bothOverloadsKeepUnitsAndLocalizedRounding() {
        val previous = Locale.getDefault(Locale.Category.FORMAT)
        try {
            for (locale in listOf(Locale.US, Locale.GERMANY, Locale.forLanguageTag("ar-EG"))) {
                Locale.setDefault(Locale.Category.FORMAT, locale)
                for (words in listOf(Int.MIN_VALUE, -1, 0, 1, 9999, 10000, 10001, 10499, 10500,
                    10501, 11500, 12500, 16777499, 16777501, Int.MAX_VALUE)) {
                    val expected = original(words)
                    assertEquals(expected, wordCountFormat(words))
                    assertEquals(expected, wordCountFormat(words.toString()))
                }
            }
        } finally {
            Locale.setDefault(Locale.Category.FORMAT, previous)
        }
    }

    @Test
    fun onlyWholeAsciiNumbersAreParsed() {
        val numeric = Regex("-?[0-9]+")
        assertEquals("", wordCountFormat(null))
        val huge = "9".repeat(4096)
        val zeros = "0".repeat(4096)
        for (raw in listOf("", "0", "-0", "000012", "-00012", "012345", "+12", " 12", "12 ",
            "-", "--1", "12\r\n", "12\u0000", "１２３", "١٢٣", "1.2万字", "雪😀", "\uD800",
            "2147483648字", huge + "字", huge + "\uDC00", zeros + "123", "-" + zeros + "1")) {
            val expected = if (numeric.matches(raw)) original(raw.toInt()) else raw
            assertEquals(expected, wordCountFormat(raw))
        }
        for (raw in listOf("2147483648", "-2147483649", "0002147483648", huge, "-$huge")) {
            val failure = runCatching { wordCountFormat(raw) }.exceptionOrNull()
            assertTrue(failure is NumberFormatException)
        }
    }

    @Test
    fun simultaneousChapterAndSourceFormattingIsIndependent() {
        val executor = Executors.newFixedThreadPool(4)
        try {
            val tasks = List(8) { worker ->
                executor.submit {
                    repeat(100) { index ->
                        val count = (worker + 1) * 100_000 + index * 537
                        val actual = if (worker % 2 == 0) wordCountFormat(count) else wordCountFormat(count.toString())
                        assertEquals(original(count), actual)
                    }
                }
            }
            tasks.forEach { it.get() }
        } finally {
            executor.shutdownNow()
        }
    }
}
