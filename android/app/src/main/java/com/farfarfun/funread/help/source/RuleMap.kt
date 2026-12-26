package com.farfarfun.funread.help.source

import com.farfarfun.funread.model.NativeCore

internal fun decodeRuleMap(json: String?, onLenient: (() -> Unit)? = null): LinkedHashMap<String, String>? {
    val fields = NativeCore.ruleFields(json?.toCharArray() ?: return null) ?: return null
    val count = fields.size / 2
    if (fields.size % 2 != 0) onLenient?.invoke()
    val result = LinkedHashMap<String, String?>(count)
    for (i in 0 until count) result[checkNotNull(fields[i * 2])] = fields[i * 2 + 1]
    // A null field must remain distinguishable from a missing key in scripts.
    @Suppress("UNCHECKED_CAST")
    return result as LinkedHashMap<String, String>
}
