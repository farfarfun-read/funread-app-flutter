package com.farfarfun.funread.utils

import android.graphics.Color
import androidx.annotation.ColorInt
import com.farfarfun.funread.model.NativeCore

object ColorUtils {
    fun isColorLight(@ColorInt color: Int): Boolean = NativeCore.colorLight(color)

    @ColorInt
    fun darkenColor(@ColorInt color: Int): Int {
        val hsv = FloatArray(3)
        Color.colorToHSV(color, hsv)
        hsv[2] *= 0.9f
        return Color.HSVToColor(Color.alpha(color), hsv)
    }
}
