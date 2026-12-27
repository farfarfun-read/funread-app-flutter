package com.farfarfun.funread.lib.theme

import android.content.Context
import android.graphics.drawable.GradientDrawable
import androidx.annotation.ColorInt
import androidx.fragment.app.Fragment
import com.farfarfun.funread.R
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.ThemeConfig
import com.farfarfun.funread.utils.ColorUtils
import com.farfarfun.funread.utils.dpToPx

/**
 * @author Karim Abou Zeid (kabouzeid)
 */
@ColorInt
fun Context.getPrimaryTextColor(dark: Boolean) =
    getColor(if (dark) R.color.md_light_primary_text else R.color.md_dark_primary_text)

@ColorInt
fun Context.getSecondaryTextColor(dark: Boolean) =
    getColor(if (dark) R.color.md_light_secondary else R.color.md_dark_secondary)

@ColorInt
fun Context.getPrimaryDisabledTextColor(dark: Boolean) =
    getColor(if (dark) R.color.md_light_disabled else R.color.md_dark_disabled)

val Context.primaryColor get() = ThemeConfig.palette.primary
val Context.accentColor get() = ThemeConfig.palette.accent
val Context.backgroundColor get() = ThemeConfig.palette.background
val Context.bottomBackground get() = ThemeConfig.palette.bottom
val Fragment.bottomBackground get() = ThemeConfig.palette.bottom
val Context.primaryTextColor get() = getPrimaryTextColor(ColorUtils.isColorLight(primaryColor))
val Fragment.primaryTextColor get() = requireContext().primaryTextColor
val Context.buttonDisabledColor get() = getPrimaryDisabledTextColor(ColorUtils.isColorLight(primaryColor))

val Context.elevation: Float
    get() {
        val value = AppConfig.elevation
        if (value >= 0) return value.toFloat().dpToPx()
        val fallback = resources.getDimension(R.dimen.toolbar_elevation)
        val attrs = theme.obtainStyledAttributes(intArrayOf(android.R.attr.elevation))
        return try {
            attrs.getFloat(0, fallback)
        } catch (_: Exception) {
            fallback
        } finally {
            attrs.recycle()
        }
    }

val Context.filletBackground: GradientDrawable
    get() {
        val background = GradientDrawable()
        background.cornerRadius = 12f.dpToPx()
        background.setColor(backgroundColor)
        return background
    }