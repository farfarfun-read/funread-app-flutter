package com.farfarfun.funread.data.entities

import android.os.Parcelable
import kotlinx.parcelize.Parcelize


@Parcelize
data class SearchKeyword(
    /** 搜索关键词 */
    var word: String = "",
    /** 使用次数 */
    var usage: Int = 1,
    /** 最后一次使用时间 */
    var lastUseTime: Long = System.currentTimeMillis()
) : Parcelable
