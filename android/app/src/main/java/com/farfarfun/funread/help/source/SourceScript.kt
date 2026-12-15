package com.farfarfun.funread.help.source

import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.GSONStrict
import com.farfarfun.funread.utils.fromJsonObject

// -1 is literal text. A missing closing tag returns 0 so substring throws only on a cache miss.
internal fun String.sourceScriptEnd(ignoreCase: Boolean = false): Int {
    if (length < 4 || (first() != '@' && first() != '<')) return -1
    if (NativeCore.available) {
        val end = NativeCore.sourceScriptEnd(toCharArray(), ignoreCase)
        if (end >= -1) return end
    }
    return when {
        startsWith("@js:", ignoreCase) -> length
        startsWith("<js>", ignoreCase) -> lastIndexOf('<')
        else -> -1
    }
}

internal fun decodeRuleMap(json: String?, onLenient: (() -> Unit)? = null): Map<String, String>? {
    if (json == null) return null
    if (NativeCore.available) {
        NativeCore.ruleFields(json.toCharArray())?.let { pairs ->
            val map = LinkedHashMap<String, String>()
            for (index in pairs.indices step 2) {
                // Gson handles duplicate names differently from a last-write-wins map.
                if (map.put(pairs[index], pairs[index + 1]) != null) return@let
            }
            return map
        }
    }
    if (onLenient != null) {
        GSONStrict.fromJsonObject<Map<String, String>>(json).getOrNull()?.let { return it }
    }
    return GSON.fromJsonObject<Map<String, String>>(json).getOrNull()?.also { onLenient?.invoke() }
}
