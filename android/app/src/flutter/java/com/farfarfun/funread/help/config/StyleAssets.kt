package com.farfarfun.funread.help.config

import com.farfarfun.funread.help.config.ReadBookConfig.Config
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonArray
import java.io.File

internal fun Config.assetPaths(root: File, hasFont: Boolean): List<String> {
    // Unrelated style fields can contain non-finite floats from an older export.
    val assets = mapOf(
        "textFont" to textFont, "bgType" to bgType, "bgStr" to bgStr,
        "bgTypeNight" to bgTypeNight, "bgStrNight" to bgStrNight,
        "bgTypeEInk" to bgTypeEInk, "bgStrEInk" to bgStrEInk
    )
    val bytes = NativeCore.styleAssets(
        GSON.toJson(assets).toCharArray(), root.absolutePath.toCharArray(), hasFont
    ) ?: throw SecurityException("阅读配置资源路径无效")
    return GSON.fromJsonArray<String>(bytes.decodeToString()).getOrThrow().also {
        require(it.size == 4)
    }
}
