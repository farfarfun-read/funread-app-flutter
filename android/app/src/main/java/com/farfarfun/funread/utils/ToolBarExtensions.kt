@file:Suppress("unused")

package com.farfarfun.funread.utils

import android.graphics.PorterDuff
import android.graphics.PorterDuffColorFilter
import android.widget.Toolbar
import androidx.core.content.ContextCompat
import com.farfarfun.funread.R

/**
 * 设置toolBar更多图标颜色
 */
fun Toolbar.setMoreIconColor(color: Int) {
    val moreIcon = ContextCompat.getDrawable(context, R.drawable.ic_more)
    if (moreIcon != null) {
        moreIcon.colorFilter = PorterDuffColorFilter(color, PorterDuff.Mode.SRC_ATOP)
        overflowIcon = moreIcon
    }
}
