package com.farfarfun.funread.model.analyzeRule

import com.farfarfun.funread.model.NativeCore

internal fun splitRule(input: String, mode: Int, code: Boolean): List<String> {
    val parts = checkNotNull(NativeCore.splitRule(input.toCharArray(), mode, code))
    if (parts.isEmpty()) throw StringIndexOutOfBoundsException(input.length)
    if (parts.size == 1) throw Error(parts[0] + "后未平衡")
    return parts.asList()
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

internal fun selectorSteps(input: String) = splitRule(input, 0, false).drop(1)

internal fun expandRule(input: String, json: Boolean, resolve: (String) -> String?): String =
    checkNotNull(NativeCore.innerRules(input.toCharArray(), json) { part ->
        (resolve(part.concatToString()) ?: if (json) "" else "null").toCharArray()
    }).concatToString()
