package com.farfarfun.funread.lib.prefs

import android.content.Context
import android.content.res.TypedArray
import android.graphics.Color
import android.util.AttributeSet

class ColorPreference(context: Context, attrs: AttributeSet) : androidx.preference.Preference(context, attrs) {
    var onSaveColor: ((Int) -> Boolean)? = null
    val color get() = getPersistedInt(Color.BLACK)

    override fun onGetDefaultValue(a: TypedArray, index: Int) = a.getInteger(index, Color.BLACK)

    override fun onSetInitialValue(defaultValue: Any?) {
        if (defaultValue is Int) persistInt(defaultValue or Color.BLACK)
    }

    fun select(value: Int) {
        if (onSaveColor?.invoke(value) == true || !callChangeListener(value)) return
        persistInt(value)
        notifyChanged()
    }
}
