package com.farfarfun.funread.ui.book.manga.entities

import com.farfarfun.funread.api.mangaFooter
import com.farfarfun.funread.model.readingProgress
import com.farfarfun.funread.ui.book.manga.config.MangaFooterConfig
import java.text.DecimalFormat

data class MangaPage(
    override val chapterIndex: Int = 0,//总章节位置
    val chapterSize: Int,//总章节数量
    val mImageUrl: String = "",//当前URL
    override val index: Int = 0,//当前章节位置
    var imageCount: Int = 0,//当前章节内容总数
    val mChapterName: String = "",//章节名称
) : BaseMangaPage {
    fun progressLabel(format: DecimalFormat) =
        readingProgress(chapterIndex, chapterSize, index, imageCount, format)

    internal fun footer(
        config: MangaFooterConfig, format: DecimalFormat, page: String, chapter: String, progress: String
    ): String = with(config) {
        val ratio = if (hideProgressRatio) "" else progressLabel(format)
        mangaFooter(config, page, chapter, progress, ratio)
    }
}
