package com.farfarfun.funread.model.analyzeRule

import com.farfarfun.funread.model.analyzeRule.AnalyzeRule.SourceRule
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.model.NativeCore

internal inline fun forEachPut(rule: String, apply: (Int, Int) -> Unit) {
    val ranges = checkNotNull(NativeCore.putRanges(rule.toCharArray()))
    for (i in ranges.indices step 2) apply(ranges[i], ranges[i + 1])
}

internal fun parseRuleParams(rule: String) =
    checkNotNull(NativeCore.ruleParams(rule.toCharArray(), AppPattern.unicodeDigits))

internal inline fun String.renderRule(params: IntArray, result: Any?, eval: (Int, String) -> String): String {
    if (params.size == 1 || (params.size == 4 && params[1] == 0)) return this
    val parts = ArrayDeque<String>(params.size / 3)
    // Scripts can change variables that appear earlier in the rule.
    for (i in params.size - 3 downTo 1 step 3) {
        val kind = params[i]
        val part = when {
            kind > 0 && result is List<*> -> (result.getOrNull(kind) as String?).orEmpty()
            kind >= 0 -> substring(params[i + 1], params[i + 2])
            else -> eval(kind, substring(params[i + 1], params[i + 2]))
        }
        parts.addFirst(part)
    }
    return parts.joinToString("")
}

internal fun SourceRule.splitReplacement() {
    val fields = checkNotNull(NativeCore.replacementFields(rule.toCharArray()))
    if (fields.size >= 4) replaceRegex = rule.substring(fields[2], fields[3])
    if (fields.size >= 6) replacement = rule.substring(fields[4], fields[5])
    if (fields.size == 7) replaceFirst = true
    rule = rule.substring(fields[0], fields[1])
}

internal fun literalReplacement(result: String, replaceRegex: String, replacement: String, first: Boolean): String? {
    if ('$' !in replacement && '\\' !in replacement &&
        replaceRegex.none { it.isSurrogate() || it in "{}()[].+*?^$\\|" }
    ) {
        NativeCore.replaceLiteral(result.toCharArray(), replaceRegex.toCharArray(),
            replacement.toCharArray(), first)?.let { return it.concatToString() }
    }
    return null
}
