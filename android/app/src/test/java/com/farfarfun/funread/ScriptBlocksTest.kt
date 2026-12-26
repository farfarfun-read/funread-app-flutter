package com.farfarfun.funread

import com.farfarfun.funread.constant.AppPattern.JS_PATTERN
import com.farfarfun.funread.model.analyzeRule.forEachRulePart
import com.farfarfun.funread.model.analyzeRule.evaluateUrl
import org.junit.Assert.assertEquals
import org.junit.Test

class ScriptBlocksTest {
    @Test
    fun scriptOffsetsAndBodiesMatchBothPatternGroups() {
        val parts = listOf("", "\u0000", "😀", "汉\n", "\ud800", "<js>", "<JS></js>", "</jS>",
            "@jS:", "@jſ:", "@JS:1", "<Js>@js:2</Js>", "<js>\n</JS>", "@result", "@CSS:", "<jſ>", "　@result@result ", ":\u0000a")
        for (a in parts) for (b in parts) for (c in parts) {
            val rule = a + b + c
            val expected = mutableListOf<Pair<Int, String>>()
            val matcher = JS_PATTERN.matcher(rule)
            val skip = rule.startsWith(':')
            var pos = if (skip) 1 else 0
            fun selector(end: Int) {
                val literal = rule.substring(pos, end).trim { it <= ' ' }
                if (literal.isNotEmpty()) expected.add(0 to literal)
            }
            while (matcher.find()) {
                selector(matcher.start())
                expected.add(1 to (matcher.group(2) ?: matcher.group(1)))
                pos = matcher.end()
            }
            selector(rule.length)
            val actual = mutableListOf<Pair<Int, String>>()
            rule.forEachRulePart(skipColon = skip) { kind, text -> actual.add(kind to text) }
            assertEquals(rule, expected, actual)

            var result = rule
            pos = 0
            fun template(end: Int) {
                val text = rule.substring(pos, end).trim()
                if (text.isNotEmpty()) result = text.replace("@result", result)
            }
            matcher.reset()
            while (matcher.find()) {
                template(matcher.start())
                result = "[$result]" + (matcher.group(2) ?: matcher.group(1))
                pos = matcher.end()
            }
            template(rule.length)
            assertEquals(rule, result, rule.evaluateUrl { body, value -> "[$value]$body" })
        }
    }
}
