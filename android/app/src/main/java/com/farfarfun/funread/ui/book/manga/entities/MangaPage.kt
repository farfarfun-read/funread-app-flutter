package com.farfarfun.funread.ui.book.manga.entities

import com.farfarfun.funread.model.NativeCore
import java.text.DecimalFormat

data class MangaPage(
    override val chapterIndex: Int = 0,//总章节位置
    val chapterSize: Int,//总章节数量
    val mImageUrl: String = "",//当前URL
    override val index: Int = 0,//当前章节位置
    var imageCount: Int = 0,//当前章节内容总数
    val mChapterName: String = "",//章节名称
) : BaseMangaPage {
    fun progressLabel(format: DecimalFormat): String {
        if (chapterSize == 0 || imageCount == 0 && chapterIndex == 0) return "0.0%"
        val ratio = when {
            NativeCore.available -> NativeCore.mangaRatio(chapterIndex, chapterSize, index, imageCount)
            imageCount == 0 -> (chapterIndex + 1.0f) / chapterSize.toDouble()
            else -> chapterIndex * 1.0f / chapterSize + 1.0f / chapterSize * (index + 1) / imageCount.toDouble()
        }
        val percent = format.format(ratio)
        return if (imageCount != 0 && percent == "100.0%" && (chapterIndex + 1 != chapterSize || index + 1 != imageCount)) {
            "99.9%"
        } else percent
    }
}
