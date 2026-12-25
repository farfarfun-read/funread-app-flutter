package com.farfarfun.funread.model.analyzeRule

import com.farfarfun.funread.model.analyzeRule.AnalyzeRule.SourceRule
import java.util.regex.Pattern

private val putPattern = Pattern.compile("@put:(\\{[^}]+?\\})", Pattern.CASE_INSENSITIVE)

internal fun forEachPut(rule: String, apply: (Int, Int) -> Unit) {
    val matcher = putPattern.matcher(rule)
    while (matcher.find()) apply(matcher.start(), matcher.end())
}

internal fun parseRuleParams(rule: String): IntArray? = null

internal fun SourceRule.splitReplacement() {
    val ruleStrS = rule.split("##")
    rule = ruleStrS[0].trim()
    if (ruleStrS.size > 1) {
        replaceRegex = ruleStrS[1]
    }
    if (ruleStrS.size > 2) {
        replacement = ruleStrS[2]
    }
    if (ruleStrS.size > 3) {
        replaceFirst = true
    }
}

internal fun literalReplacement(result: String, replaceRegex: String, replacement: String, first: Boolean): String? = null
