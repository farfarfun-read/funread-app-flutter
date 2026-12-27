package com.farfarfun.funread.model.analyzeRule

import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.RuleTemplate

internal fun RuleTemplate.renderRule(result: Any?, eval: (Int, String) -> String): Array<String> {
    fixed?.let { return it }
    return checkNotNull(NativeCore.renderRule(text.toCharArray(), params, result is List<*>) { i ->
        val kind = params[i]
        val value = if (kind > 0) ((result as List<*>).getOrNull(kind) as String?).orEmpty()
            else eval(kind, text.substring(params[i + 1], params[i + 2]))
        value.toCharArray()
    })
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
