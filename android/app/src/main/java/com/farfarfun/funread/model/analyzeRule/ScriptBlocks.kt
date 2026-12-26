package com.farfarfun.funread.model.analyzeRule

import com.farfarfun.funread.constant.AppPattern.JS_PATTERN
import com.farfarfun.funread.model.NativeCore

internal val foldLongS by lazy { JS_PATTERN.matcher("@jſ:").find() }

internal inline fun String.forEachScript(block: (start: Int, end: Int, body: String) -> Unit) {
    val ranges = checkNotNull(NativeCore.jsRanges(toCharArray(), foldLongS))
    for (i in ranges.indices step 3) {
        val start = ranges[i]
        block(start, ranges[i + 2], substring(start + 4, ranges[i + 1]))
    }
}

internal fun rulePrefix(rule: String, json: Boolean) =
    NativeCore.rulePrefix(rule.take(7).toCharArray(), json).also { check(it >= 0) }

internal inline fun <T> interleave(groups: List<List<T>>, add: (T) -> Unit) {
    if (groups.isEmpty()) return
    val pairs = checkNotNull(NativeCore.interleave(IntArray(groups.size) { groups[it].size }))
    for (i in pairs.indices step 2) add(groups[pairs[i]][pairs[i + 1]])
}

internal fun inlineVariable(length: Int) = NativeCore.inlineVariable(length)
