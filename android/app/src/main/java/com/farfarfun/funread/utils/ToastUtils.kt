@file:Suppress("unused")

package com.farfarfun.funread.utils

import android.content.Context
import android.graphics.drawable.GradientDrawable
import kotlin.math.ceil
import android.widget.FrameLayout
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.view.Gravity
import kotlin.math.roundToInt
import android.widget.TextView
import android.widget.Toast
import androidx.fragment.app.Fragment
import com.farfarfun.funread.R
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.lib.theme.getPrimaryTextColor

private var toast: Toast? = null

fun Context.toastOnUi(message: Int, duration: Int = Toast.LENGTH_SHORT) {
    toastOnUi(getString(message), duration)
}

@Suppress("DEPRECATION")
fun Context.toastOnUi(message: CharSequence?, duration: Int = Toast.LENGTH_SHORT) {
    runOnUI {
        kotlin.runCatching {
            toast?.cancel()
            val root = FrameLayout(this)
            val density = resources.displayMetrics.density
            val color = getPrimaryTextColor(ColorUtils.isColorLight(bottomBackground))
            val label = TextView(this).apply {
                id = R.id.tv_text
                gravity = Gravity.CENTER_HORIZONTAL
                val side = (16 * density).roundToInt()
                setPadding(side, (8 * density).roundToInt(), side, (10 * density).roundToInt())
                setTextColor(color)
                text = message
            }
            root.addView(label, WRAP_CONTENT, WRAP_CONTENT)
            // Keep the rounded card's shadow insets on pre-Android 11 custom toasts.
            val radius = 10f.dpToPx()
            val shadow = 2f.dpToPx()
            val corner = radius * (1 - kotlin.math.cos(Math.PI / 4))
            val x = ceil(shadow + corner).toInt()
            val y = ceil(1.5 * shadow + corner).toInt()
            root.setPadding(x, y, x, y)
            label.background = GradientDrawable().apply {
                cornerRadius = radius
                setColor(bottomBackground)
            }
            label.elevation = shadow
            toast = Toast(this).also {
                it.view = root
                it.duration = duration
                it.show()
            }
        }
    }
}

fun Context.longToastOnUi(message: Int) {
    toastOnUi(message, Toast.LENGTH_LONG)
}

fun Context.longToastOnUi(message: CharSequence?) {
    toastOnUi(message, Toast.LENGTH_LONG)
}

fun Fragment.toastOnUi(message: Int) = requireActivity().toastOnUi(message)

fun Fragment.toastOnUi(message: CharSequence) = requireActivity().toastOnUi(message)

fun Fragment.longToast(message: Int) = requireContext().longToastOnUi(message)

fun Fragment.longToast(message: CharSequence) = requireContext().longToastOnUi(message)
