package com.farfarfun.funread.api

import com.farfarfun.funread.constant.AppLog
import me.ag2s.epublib.domain.Resource
import me.ag2s.epublib.util.ResourceUtil

internal fun chapterResource(title: String, text: String, model: String, href: String): Resource =
    ResourceUtil.createChapterResource(title.replace("🔒", ""), text, model, href)

internal fun publicResource(
    name: String, author: String, intro: String?, kind: String?, words: String?, model: String, href: String
): Resource = ResourceUtil.createPublicResource(name, author, intro, kind, words, model, href)

private val regexEpisode = Regex("\\d+(-\\d+)?(,\\d+(-\\d+)?)*")

internal fun validExportScope(text: String) = text.matches(regexEpisode)

internal fun exportVolumes(scope: String, count: Int, size: Int): List<IntArray> {
    require(size > 0)
    val selected = sortedSetOf<Int>()
    for (item in scope.split(',')) {
        val left = item.substringBefore('-').toInt()
        val right = item.substringAfter('-').toInt()
        if (left > right) {
            AppLog.put("Error expression : $item; left > right")
            continue
        }
        require(left > 0)
        for (chapter in left..minOf(right, count)) selected.add(chapter - 1)
    }
    return selected.chunked(size) { it.toIntArray() }
}
