package com.farfarfun.funread

import com.farfarfun.funread.model.analyzeRule.RuleAnalyzer
import org.junit.Assert.assertEquals
import org.junit.Test

class RuleAnalyzerTest {

    @Test
    fun splitRule_splitsByLogicalAndOrInterleave() {
        val analyzerAnd = RuleAnalyzer("div.title@text&&span.author@text")
        val andParts = analyzerAnd.splitRule("&&", "||", "%%")
        assertEquals("&&", analyzerAnd.elementsType)
        assertEquals(listOf("div.title@text", "span.author@text"), andParts)

        val analyzerOr = RuleAnalyzer("h1@text||h2@text||title@text")
        val orParts = analyzerOr.splitRule("&&", "||", "%%")
        assertEquals("||", analyzerOr.elementsType)
        assertEquals(listOf("h1@text", "h2@text", "title@text"), orParts)
    }

    @Test
    fun splitRule_preservesDelimitersInsideBrackets() {
        val analyzer = RuleAnalyzer("div[class='a||b']@text||span@text")
        val parts = analyzer.splitRule("&&", "||", "%%")
        assertEquals("||", analyzer.elementsType)
        assertEquals(listOf("div[class='a||b']@text", "span@text"), parts)
    }

    @Test
    fun innerRule_replacesBalancedEmbeddedExpressions() {
        val analyzer = RuleAnalyzer("https://example.com/book/{{id}}/{{page}}", code = true)
        val rendered = analyzer.innerRule("{{", "}}") { key ->
            when (key) {
                "id" -> "42"
                "page" -> "3"
                else -> ""
            }
        }
        assertEquals("https://example.com/book/42/3", rendered)
    }
}
