package com.farfarfun.funread.model.analyzeRule

import com.farfarfun.funread.model.NativeCore

internal class RuleAnalyzer(
    private val input: String, private val code: Boolean = false, private val start: Int = 0
) {
    var elementsType = ""
        private set

    fun splitRule(vararg operators: String): List<String> {
        val mode = operators.size
        require(when (mode) {
            1 -> operators[0] == "@"
            2, 3 -> operators[0] == "&&" && operators[1] == "||" && (mode == 2 || operators[2] == "%%")
            else -> false
        })
        val offsets = checkNotNull(NativeCore.offsets(input.toCharArray(start, input.length), mode, code))
        if (offsets.isNotEmpty() && offsets[0] < 0) {
            throw Error(input.substring(0, start + offsets[0].inv()) + "后未平衡")
        }
        elementsType = when {
            mode == 1 -> "@"
            offsets.isEmpty() -> ""
            else -> input.substring(start + offsets[0], start + offsets[0] + 2)
        }
        return buildList(offsets.size + 1) {
            var begin = start
            for (offset in offsets) {
                add(input.substring(begin, start + offset))
                begin = start + offset + elementsType.length
            }
            add(input.substring(begin))
        }
    }
}

// No branch callback means a single rule, whose null/empty semantics belong to the parser.
internal fun <T : Any> branches(
    input: String, code: Boolean = false, scalar: Boolean = false, keepEmpty: Boolean = false,
    read: (String) -> List<T>?
): List<T>? {
    val parts = ArrayList<List<T>>()
    val order = checkNotNull(NativeCore.branches(input.toCharArray(), code, scalar, keepEmpty) { start, end ->
        val values = read(input.substring(start, end)).orEmpty()
        parts.add(values)
        values.size
    })
    if (order.size == 1) {
        if (order[0] < 0) throw Error(input.substring(0, order[0].inv()) + "后未平衡")
        return parts.flatten()
    }
    if (parts.isEmpty()) return null
    return buildList(order.size / 2) {
        for (i in order.indices step 2) {
            // A JSON array can contain null even when the Java API declares a non-null item.
            val value: T? = parts[order[i]][order[i + 1]]
            if (value != null) add(value)
        }
    }
}

internal fun branchText(input: String, code: Boolean = false, read: (String) -> String?): String? =
    branches(input, code, scalar = true) { part ->
        read(part)?.takeIf { it.isNotEmpty() }?.let { listOf(it) }
    }?.joinToString("\n")

internal fun selectorSteps(input: String): List<String> {
    var pos = 0
    while (input[pos] == '@' || input[pos] < '!') pos++
    return RuleAnalyzer(input, start = pos).splitRule("@")
}

internal fun expandRule(input: String, json: Boolean, resolve: (String) -> String?): String =
    checkNotNull(NativeCore.innerRules(input.toCharArray(), json) { part ->
        (resolve(part.concatToString()) ?: if (json) "" else "null").toCharArray()
    }).concatToString()
