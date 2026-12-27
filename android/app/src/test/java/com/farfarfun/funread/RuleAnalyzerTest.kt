package com.farfarfun.funread

import com.farfarfun.funread.model.analyzeRule.expandRule
import com.farfarfun.funread.model.analyzeRule.splitRule
import org.junit.Assert.assertEquals
import org.junit.Test

class RuleAnalyzerTest {

    @Test
    fun splitRule_splitsByLogicalAndOrInterleave() {
        assertEquals(listOf("&&", "div.title@text", "span.author@text"),
            splitRule("div.title@text&&span.author@text", 3, false))
        assertEquals(listOf("||", "h1@text", "h2@text", "title@text"),
            splitRule("h1@text||h2@text||title@text", 3, false))
    }

    @Test
    fun splitRule_preservesDelimitersInsideBrackets() {
        assertEquals(listOf("||", "div[class='a||b']@text", "span@text"),
            splitRule("div[class='a||b']@text||span@text", 3, false))
    }

    @Test
    fun innerRule_replacesBalancedEmbeddedExpressions() {
        val rendered = expandRule("https://example.com/book/{{id}}/{{page}}", false) { key ->
            when (key) {
                "id" -> "42"
                "page" -> "3"
                else -> ""
            }
        }
        assertEquals("https://example.com/book/42/3", rendered)
    }
}
