package com.farfarfun.funread.model.analyzeRule

import java.util.regex.Pattern
import com.farfarfun.funread.model.NativeCore

internal val foldLongS by lazy { Pattern.compile("s", Pattern.CASE_INSENSITIVE).matcher("ſ").matches() }

internal inline fun String.forEachRulePart(
    skipColon: Boolean = false, block: (kind: Int, text: String) -> Unit
) {
    val parts = checkNotNull(NativeCore.scriptParts(toCharArray(), foldLongS, skipColon))
    for (i in parts.indices step 3) block(parts[i], substring(parts[i + 1], parts[i + 2]))
}

internal fun String.evaluateUrl(evaluate: (String, String) -> String) =
    checkNotNull(NativeCore.evaluateUrl(toCharArray(), foldLongS) { script, previous ->
        evaluate(script, previous).toCharArray()
    })

internal fun inlineVariable(length: Int) = NativeCore.inlineVariable(length)
