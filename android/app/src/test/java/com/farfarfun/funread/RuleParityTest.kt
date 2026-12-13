package com.farfarfun.funread

import com.farfarfun.funread.model.analyzeRule.RuleAnalyzer
import com.farfarfun.funread.data.entities.rule.ExploreKind
import com.farfarfun.funread.help.source.parseExploreKinds
import com.farfarfun.funread.model.NativeCore
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test

class RuleParityTest {
    @Test
    fun discoveryCategoryBoundaries() {
        assumeTrue(NativeCore.available)
        val parts = listOf("", "分类", "😀::url", "A::", "::", "X::::Y", "&", "a&b", "x::a::b", "IPv6::http://[::1]", "JS::{{a::b}}")
        for (a in parts) for (b in parts) for (sep in listOf("", "&&", "\n", "\r\n", "&&&&\n", "&&&")) {
            val rule = a + sep + b
            val expected = rule.split("(&&|\n)+".toRegex()).map {
                val fields = it.split("::")
                ExploreKind(fields.first(), fields.getOrNull(1))
            }
            assertNotNull(NativeCore.exploreRanges(rule.toCharArray()))
            assertEquals(rule, expected, parseExploreKinds(rule))
            val rss = rule.split("(&&|\n)+".toRegex()).map {
                ExploreKind(it.substringBefore("::"), if ("::" in it) it.substringAfter("::") else null)
            }
            assertNotNull(NativeCore.exploreRanges(rule.toCharArray(), true))
            assertEquals(rule, rss, parseExploreKinds(rule, rss = true))
        }
    }

    @Test
    fun compareNativeAndOriginal() {
        if (System.getenv("REQUIRE_RUST_RULES") == "1") assertTrue(NativeCore.available)
        assumeTrue(NativeCore.available)
        val expressions = listOf(
            "div.title@text", "span[data='a||b']@text", "a:not([href='a@b'])",
            "😀正文", "li:matches(a&&b)", "a[b[c]]", "f(')')", "a(b(c))",
            "items[?(@.price<10 && @.valid)]", "h1", "", "span[title='%%']"
        )
        for (code in listOf(true, false)) {
            for (ops in listOf(arrayOf("@"), arrayOf("&&", "||"), arrayOf("&&", "||", "%%"))) {
                for (left in expressions) for (right in expressions) for (op in ops) {
                    val rule = left + op + right + ops.first() + "末"
                    val original = RuleAnalyzer(rule, code)
                    val native = RuleAnalyzer(rule, code)
                    assertNotNull(rule, NativeCore.offsets(rule.toCharArray(), ops.size, code))
                    assertEquals(rule, original.splitOriginal(*ops), native.splitRule(*ops))
                    assertEquals(rule, original.elementsType, native.elementsType)
                }
            }
        }
    }
}
