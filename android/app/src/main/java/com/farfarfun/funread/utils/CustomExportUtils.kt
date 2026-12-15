package com.farfarfun.funread.utils

import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.NativeCore

// 匹配待“输入的章节”字符串
private val regexEpisode = Regex("\\d+(-\\d+)?(,\\d+(-\\d+)?)*")

/**
 * 是否启用自定义导出
 *
 * @author Discut
 */
fun enableCustomExport(): Boolean {
    return AppConfig.enableCustomExport && AppConfig.exportType == 1
}

/**
 * 验证 输入的范围 是否正确
 *
 * @since 1.0.0
 * @author Discut
 * @param text 输入的范围 字符串
 * @return 是否正确
 */
fun verificationField(text: String): Boolean {
    if (NativeCore.available && text.all { it.code < 128 }) {
        return NativeCore.exportScope(text.toByteArray())
    }
    return text.matches(regexEpisode)
}
