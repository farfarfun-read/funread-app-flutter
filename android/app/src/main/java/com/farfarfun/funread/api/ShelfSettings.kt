package com.farfarfun.funread.api

import com.farfarfun.funread.appCtx
import androidx.core.content.edit
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.defaultSharedPreferences

internal fun shelfSettings(draft: IntArray? = null): IntArray {
    val before = with(AppConfig) {
        intArrayOf(bookGroupStyle, bookshelfLayout, bookshelfSort,
            showUnread.compareTo(false), showLastUpdateTime.compareTo(false),
            showWaitUpCount.compareTo(false), showBookshelfFastScroller.compareTo(false))
    }
    val after = checkNotNull(NativeCore.shelfSettings(before, draft ?: before))
    if (after[7] == 0) return after
    val keys = listOf(PreferKey.bookGroupStyle, PreferKey.bookshelfLayout, PreferKey.bookshelfSort,
        PreferKey.showUnread, PreferKey.showLastUpdateTime, PreferKey.showWaitUpCount,
        PreferKey.showBookshelfFastScroller)
    appCtx.defaultSharedPreferences.edit {
        keys.forEachIndexed { i, key ->
            if (before[i] != after[i]) {
                if (i < 3) putInt(key, after[i]) else putBoolean(key, after[i] == 1)
            }
        }
    }
    return after
}
