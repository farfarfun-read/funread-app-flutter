package com.farfarfun.funread.data.entities.rule

import android.view.View
import com.google.android.flexbox.FlexboxLayout

internal fun FlexChildStyle.applyTo(view: View) {
    val params = view.layoutParams as FlexboxLayout.LayoutParams
    params.flexGrow = layout_flexGrow
    params.flexShrink = layout_flexShrink
    params.alignSelf = when (layout_alignSelf) {
        "flex_start" -> 0
        "flex_end" -> 1
        "center" -> 2
        "baseline" -> 3
        "stretch" -> 4
        else -> -1
    }
    params.flexBasisPercent = layout_flexBasisPercent
    params.isWrapBefore = layout_wrapBefore
}
