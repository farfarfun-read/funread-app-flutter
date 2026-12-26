package com.farfarfun.funread.model.analyzeRule

import com.farfarfun.funread.constant.AppPattern.JS_PATTERN
import com.farfarfun.funread.model.NativeCore

internal val foldLongS by lazy { JS_PATTERN.matcher("@jſ:").find() }

internal inline fun String.forEachRulePart(
    url: Boolean = false, skipColon: Boolean = false, block: (kind: Int, text: String) -> Unit
) {
    val parts = checkNotNull(NativeCore.scriptParts(toCharArray(), foldLongS, url, skipColon))
    for (i in parts.indices step 3) block(parts[i], substring(parts[i + 1], parts[i + 2]))
}

internal inline fun String.evaluateUrl(evaluate: (String, String) -> String): String {
    var result = this
    forEachRulePart(url = true) { kind, text ->
        result = when (kind) {
            0 -> text
            1 -> evaluate(text, result)
            2 -> checkNotNull(NativeCore.replaceLiteral(
                text.toCharArray(), "@result".toCharArray(), result.toCharArray()
            )).concatToString()
            else -> error("无效链接规则")
        }
    }
    return result
}

internal fun rulePrefix(rule: String, json: Boolean) =
    NativeCore.rulePrefix(rule.take(7).toCharArray(), json).also { check(it >= 0) }

internal inline fun <T> interleave(groups: List<List<T>>, add: (T) -> Unit) {
    if (groups.isEmpty()) return
    val pairs = checkNotNull(NativeCore.interleave(IntArray(groups.size) { groups[it].size }))
    for (i in pairs.indices step 2) add(groups[pairs[i]][pairs[i + 1]])
}

internal fun inlineVariable(length: Int) = NativeCore.inlineVariable(length)
