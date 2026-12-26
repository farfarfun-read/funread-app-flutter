package com.farfarfun.funread.utils

import com.farfarfun.funread.model.NativeCore
import java.text.DecimalFormat

object StringUtils {
    fun wordCountFormat(words: Int): String = display(words, null)

    fun wordCountFormat(wc: String?): String = display(0, wc)

    private fun display(words: Int, raw: String?): String {
        // A scaled count needs a localized prefix. Other labels are already complete.
        val scaled = DoubleArray(1)
        val label = checkNotNull(NativeCore.wordCount(words, raw, scaled))
        return if (scaled[0] == 0.0) label else DecimalFormat("#.#").format(scaled[0]) + label
    }
}
