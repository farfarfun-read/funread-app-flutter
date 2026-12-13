package com.farfarfun.funread.model.analyzeRule

import com.farfarfun.funread.constant.AppPattern.JS_PATTERN
import com.farfarfun.funread.model.NativeCore

internal inline fun String.forEachScript(block: (start: Int, end: Int, body: String) -> Unit) {
    // ICU can case-fold long s in the tag, unlike the JVM matcher.
    val ranges = if (NativeCore.available && 'ſ' !in this) NativeCore.jsRanges(toCharArray()) else null
    if (ranges == null) {
        val matcher = JS_PATTERN.matcher(this)
        while (matcher.find()) {
            block(matcher.start(), matcher.end(), matcher.group(2) ?: matcher.group(1))
        }
        return
    }
    for (i in ranges.indices step 3) {
        val start = ranges[i]
        block(start, ranges[i + 2], substring(start + 4, ranges[i + 1]))
    }
}
