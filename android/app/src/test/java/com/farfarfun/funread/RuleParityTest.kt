package com.farfarfun.funread

import com.farfarfun.funread.model.analyzeRule.RuleAnalyzer
import com.farfarfun.funread.model.analyzeRule.RustRules
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test

class RuleParityTest {
    @Test
    fun compareNativeAndOriginal() {
        if (System.getenv("REQUIRE_RUST_RULES") == "1") assertTrue(RustRules.available)
        assumeTrue(RustRules.available)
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
                    assertNotNull(rule, RustRules.offsets(rule.toCharArray(), ops.size, code))
                    assertEquals(rule, original.splitOriginal(*ops), native.splitRule(*ops))
                    assertEquals(rule, original.elementsType, native.elementsType)
                }
            }
        }
    }
}
