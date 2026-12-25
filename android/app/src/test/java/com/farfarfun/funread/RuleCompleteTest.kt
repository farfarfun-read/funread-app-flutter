package com.farfarfun.funread

import com.farfarfun.funread.help.RuleComplete
import com.farfarfun.funread.model.NativeCore
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test

class RuleCompleteTest {
    @Test
    fun completeSourceAndFeedFieldsLikeJavaRegex() {
        assumeTrue(NativeCore.available)
        val fields = listOf("", "h1", "tag.img", "img", "img.cover-1", "img.书", "img[@id]", "//img[1]", "img[x]||img[y]", "img[]",
            "//a", "@Xpath://img", "a@html", "img@text()", "//img//text()", "x@ownText", "x/textNodes",
            "attr", "href", "content", "alt", "all", "value", "src", "context", "a@js:b", "<js>",
            "@Json:x", "$.list", "{{id}}", "##regex", ":a", "雪😀", "a\n", "\uD800")
        var completed = 0
        for (previous in listOf(null, "list", "$.book", "x@js:result")) {
            for (field in fields) for (next in listOf("", "||img", "&&a@href", "%%text", "|||x", "&&")) {
                for (tail in listOf("", "##a##b", ",{a:1}##x")) for (kind in 0..4) {
                    val input = field + next + tail
                    val expected = RuleComplete.original(input, previous, kind)
                    val actual = RuleComplete.autoComplete(input, previous, kind)
                    assertEquals("input=$input previous=$previous kind=$kind", expected, actual)
                    if (input != expected && NativeCore.completeRule(input.toCharArray(),
                            previous.orEmpty().toCharArray(), kind) != null) completed++
                }
            }
        }
        assertTrue("Only $completed changes handled in Rust", completed > 1000)
        assertEquals(null, RuleComplete.autoComplete(null))
    }
}
