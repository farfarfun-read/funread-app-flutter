package com.farfarfun.funread.ui.book.read

import android.content.res.ColorStateList
import android.view.View
import com.farfarfun.funread.R
import com.farfarfun.funread.lib.theme.accentColor

internal fun ReadBookActivity.installReaderSurface() {
    fun cursor(id: Int, icon: Int) {
        checkNotNull(findViewById<View>(id)).apply {
            setBackgroundResource(icon)
            backgroundTintList = ColorStateList.valueOf(context.accentColor)
        }
    }
    cursor(R.id.cursor_left, R.drawable.ic_cursor_left)
    cursor(R.id.cursor_right, R.drawable.ic_cursor_right)
}
