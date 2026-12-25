package com.farfarfun.funread.model.analyzeRule

import com.farfarfun.funread.constant.AppPattern.JS_PATTERN

internal inline fun String.forEachScript(block: (start: Int, end: Int, body: String) -> Unit) {
    val matcher = JS_PATTERN.matcher(this)
    while (matcher.find()) {
        block(matcher.start(), matcher.end(), matcher.group(2) ?: matcher.group(1))
    }
}

internal fun rulePrefix(rule: String, json: Boolean): Int {
    return when {
        rule.startsWith("@CSS:", true) -> 1
        rule.startsWith("@@") -> 2
        rule.startsWith("@XPath:", true) -> 3
        rule.startsWith("@Json:", true) -> 4
        json || rule.startsWith("$.") || rule.startsWith("$[") -> 5
        rule.startsWith("/") -> 6
        else -> 0
    }
}

internal inline fun <T> interleave(groups: List<List<T>>, add: (T) -> Unit) {
    if (groups.isEmpty()) return
    for (row in groups.first().indices) for (group in groups) {
        if (row < group.size) add(group[row])
    }
}

internal fun inlineVariable(length: Int) = length in 0 until 10000
