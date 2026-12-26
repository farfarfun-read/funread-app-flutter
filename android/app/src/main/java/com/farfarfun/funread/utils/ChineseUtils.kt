package com.farfarfun.funread.utils

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.model.NativeCore

object ChineseUtils {
    fun s2t(content: String) = convert(content, true)
    fun t2s(content: String) = convert(content, false)

    private fun convert(content: String, traditional: Boolean): String {
        val result = NativeCore.chinese(content.toCharArray(), traditional) {
            val file = if (traditional) "s2t" else "t2s"
            appCtx.assets.open("chinese/$file.txt").use { it.readBytes() }
        }
        return checkNotNull(result) { "Cannot load Chinese dictionary" }.concatToString()
    }

    fun clear() = NativeCore.clearChinese()
}
