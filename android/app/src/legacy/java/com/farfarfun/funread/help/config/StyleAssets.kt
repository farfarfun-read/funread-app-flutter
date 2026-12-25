package com.farfarfun.funread.help.config

import com.farfarfun.funread.help.config.ReadBookConfig.Config
import com.farfarfun.funread.utils.FileUtils
import java.io.File

internal fun Config.assetPaths(root: File, hasFont: Boolean): List<String> {
    fun background(type: Int, value: String): String {
        if (type != 2) return value
        val name = FileUtils.getName(value)
        if (name == "." || name == ".." || '\u0000' in value) {
            throw SecurityException("背景路径超出配置目录")
        }
        return FileUtils.getPath(root, "bg", name)
    }
    return listOf(
        if (hasFont) FileUtils.getPath(root, "font", textFont) else "",
        background(bgType, bgStr), background(bgTypeNight, bgStrNight),
        background(bgTypeEInk, bgStrEInk)
    )
}
