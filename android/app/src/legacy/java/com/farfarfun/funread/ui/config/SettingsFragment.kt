package com.farfarfun.funread.ui.config

import androidx.core.view.MenuProvider
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.utils.setEdgeEffectColor

typealias SettingsFragment = com.farfarfun.funread.lib.prefs.fragment.PreferenceFragment

internal fun SettingsFragment.bindSettingsViews() {
    listView.setEdgeEffectColor(requireContext().primaryColor)
    if (this is MenuProvider) activity?.addMenuProvider(this, viewLifecycleOwner)
}
