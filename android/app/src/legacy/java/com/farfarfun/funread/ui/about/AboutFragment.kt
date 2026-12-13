package com.farfarfun.funread.ui.about

import android.os.Bundle
import android.view.View
import androidx.preference.Preference
import androidx.preference.PreferenceFragmentCompat
import com.farfarfun.funread.R
import com.farfarfun.funread.utils.dpToPx

class AboutFragment : PreferenceFragmentCompat() {
    private val actions by lazy { AboutActions(requireActivity() as AboutActivity, childFragmentManager) }

    override fun onCreatePreferences(savedInstanceState: Bundle?, rootKey: String?) {
        addPreferencesFromResource(R.xml.about)
    }

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        listView.overScrollMode = View.OVER_SCROLL_NEVER
        listView.clipToPadding = false
        listView.setPadding(
            listView.paddingLeft,
            listView.paddingTop,
            listView.paddingRight,
            24.dpToPx()
        )
    }

    override fun onPreferenceTreeClick(preference: Preference): Boolean {
        actions.perform(preference.key)
        return super.onPreferenceTreeClick(preference)
    }

    internal fun showUpdateLog() = actions.showUpdateLog()
    internal fun checkUpdate() = actions.checkUpdate()
}
