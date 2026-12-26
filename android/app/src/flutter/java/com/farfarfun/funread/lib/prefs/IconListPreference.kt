package com.farfarfun.funread.lib.prefs

import android.content.Context
import android.util.AttributeSet
import androidx.core.content.res.use
import androidx.preference.ListPreference
import com.farfarfun.funread.R

// SettingsFragment renders both the selected icon and the picker in Flutter.
class IconListPreference(context: Context, attrs: AttributeSet) : ListPreference(context, attrs) {
    private val names = context.obtainStyledAttributes(attrs, R.styleable.IconListPreference).use {
        it.getTextArray(R.styleable.IconListPreference_icons)
    }

    fun iconName(value: String?): String? {
        val index = findIndexOfValue(value ?: return null)
        return names?.getOrNull(index)?.toString() ?: value
    }
}
