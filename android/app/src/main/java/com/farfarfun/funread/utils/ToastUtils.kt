@file:Suppress("unused")

package com.farfarfun.funread.utils

import android.view.LayoutInflater
import android.annotation.SuppressLint
import android.content.Context
import android.graphics.drawable.GradientDrawable
import kotlin.math.ceil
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

@SuppressLint("InflateParams")
@Suppress("DEPRECATION")
fun Context.toastOnUi(message: CharSequence?, duration: Int = Toast.LENGTH_SHORT) {
    runOnUI {
        kotlin.runCatching {
            toast?.cancel()
            toast = Toast(this)
            val isLight = ColorUtils.isColorLight(bottomBackground)
            val root = LayoutInflater.from(this).inflate(R.layout.view_toast, null)
            val tvText = checkNotNull(root.findViewById<TextView>(R.id.tv_text))
            toast?.view = root
            // Keep the rounded card's shadow insets on pre-Android 11 custom toasts.
            val radius = 10f.dpToPx()
            val shadow = 2f.dpToPx()
            val corner = radius * (1 - kotlin.math.cos(Math.PI / 4))
            val x = ceil(shadow + corner).toInt()
            val y = ceil(1.5 * shadow + corner).toInt()
            root.setPadding(x, y, x, y)
            tvText.background = GradientDrawable().apply {
                cornerRadius = radius
                setColor(bottomBackground)
            }
            tvText.elevation = shadow
            tvText.setTextColor(getPrimaryTextColor(isLight))
            tvText.text = message
            toast?.duration = duration
            toast?.show()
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
