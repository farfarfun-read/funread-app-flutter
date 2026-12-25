package com.farfarfun.funread.help.source

import com.farfarfun.funread.model.NativeCore

internal fun String.sourceScriptEnd(ignoreCase: Boolean = false): Int {
    if (length < 4 || (first() != '@' && first() != '<')) return -1
    return NativeCore.sourceScriptEnd(toCharArray(), ignoreCase).also { check(it >= -1) }
}

internal fun ruleFields(json: String) = NativeCore.ruleFields(json.toCharArray())
