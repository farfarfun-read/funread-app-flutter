package com.farfarfun.funread.lib.prefs

import android.content.Context
import android.util.AttributeSet

class Preference(context: Context, attrs: AttributeSet) : androidx.preference.Preference(context, attrs) {
    internal var onLongClick: ((preference: Preference) -> Boolean)? = null
        private set

    fun onLongClick(listener: (preference: Preference) -> Boolean) {
        onLongClick = listener
    }
}
