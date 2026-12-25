package com.farfarfun.funread

import com.farfarfun.funread.constant.AppPattern.JS_PATTERN
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.analyzeRule.forEachScript
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Test

class ScriptBlocksTest {
    @Test
    fun scriptOffsetsAndBodiesMatchBothPatternGroups() {
        assumeTrue(NativeCore.available)
        val parts = listOf("", "\u0000", "😀", "汉\n", "\ud800", "<js>", "<JS></js>", "</jS>",
            "@jS:", "@jſ:", "@JS:1", "<Js>@js:2</Js>", "<js>\n</JS>", "@result", "@CSS:", "<jſ>")
        for (a in parts) for (b in parts) for (c in parts) {
            val rule = a + b + c
            val matcher = JS_PATTERN.matcher(rule)
            val expected = mutableListOf<Triple<Int, Int, String>>()
            while (matcher.find()) {
                expected.add(Triple(matcher.start(), matcher.end(), matcher.group(2) ?: matcher.group(1)))
            }
            val actual = mutableListOf<Triple<Int, Int, String>>()
            rule.forEachScript { start, end, body -> actual.add(Triple(start, end, body)) }
            assertEquals(expected, actual)
        }
    }
}
