package com.farfarfun.funread.help.source

import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.GSONStrict
import com.farfarfun.funread.utils.fromJsonObject

internal fun decodeRuleMap(json: String?, onLenient: (() -> Unit)? = null): Map<String, String>? {
    if (json == null) return null
    ruleFields(json)?.let { pairs ->
        val map = LinkedHashMap<String, String>()
        for (index in pairs.indices step 2) {
            // Gson handles duplicate names differently from a last-write-wins map.
            if (map.put(pairs[index], pairs[index + 1]) != null) return@let
        }
        return map
    }
    if (onLenient != null) {
        GSONStrict.fromJsonObject<Map<String, String>>(json).getOrNull()?.let { return it }
    }
    return GSON.fromJsonObject<Map<String, String>>(json).getOrNull()?.also { onLenient?.invoke() }
}
