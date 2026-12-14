package com.farfarfun.funread.ui.config

import android.annotation.SuppressLint
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.help.config.ThemeConfig
import com.farfarfun.funread.utils.getPrefString
import com.farfarfun.funread.utils.putPrefInt
import android.widget.SeekBar
import com.farfarfun.funread.databinding.DialogEditTextBinding
import com.farfarfun.funread.databinding.DialogImageBlurringBinding
import com.farfarfun.funread.lib.dialogs.alert
import com.farfarfun.funread.lib.dialogs.selector
import com.farfarfun.funread.ui.widget.seekbar.SeekBarChangeListener
import com.farfarfun.funread.utils.getPrefInt
import com.farfarfun.funread.utils.removePref

internal fun ThemeConfigFragment.themeOption(key: String) {
    when (key) {
        PreferKey.bgImage, PreferKey.bgImageN -> selectBgAction(key == PreferKey.bgImageN)
        else -> alertSaveTheme(key)
    }
}

@SuppressLint("InflateParams")
private fun ThemeConfigFragment.alertSaveTheme(key: String) {
    alert(R.string.theme_name) {
        val alertBinding = DialogEditTextBinding.inflate(layoutInflater).apply {
            editView.hint = "name"
        }
        customView { alertBinding.root }
        okButton {
            alertBinding.editView.text?.toString()?.let { themeName ->
                when (key) {
                    "saveDayTheme" -> {
                        ThemeConfig.saveDayTheme(requireContext(), themeName)
                    }

                    "saveNightTheme" -> {
                        ThemeConfig.saveNightTheme(requireContext(), themeName)
                    }
                }
            }
        }
        cancelButton()
    }
}

private fun ThemeConfigFragment.selectBgAction(isNight: Boolean) {
    val bgKey = if (isNight) PreferKey.bgImageN else PreferKey.bgImage
    val blurringKey = if (isNight) PreferKey.bgImageNBlurring else PreferKey.bgImageBlurring
    val actions = arrayListOf(
        getString(R.string.background_image_blurring),
        getString(R.string.select_image)
    )
    if (!getPrefString(bgKey).isNullOrEmpty()) {
        actions.add(getString(R.string.delete))
    }
    context?.selector(items = actions) { _, i ->
        when (i) {
            0 -> alertImageBlurring(blurringKey) {
                upTheme(isNight)
            }

            1 -> chooseBackground(isNight)

            2 -> {
                removePref(bgKey)
                upTheme(isNight)
            }
        }
    }
}

private fun ThemeConfigFragment.alertImageBlurring(preferKey: String, success: () -> Unit) {
    alert(R.string.background_image_blurring) {
        val alertBinding = DialogImageBlurringBinding.inflate(layoutInflater).apply {
            getPrefInt(preferKey, 0).let {
                seekBar.progress = it
                textViewValue.text = it.toString()
            }
            seekBar.setOnSeekBarChangeListener(object : SeekBarChangeListener {
                override fun onProgressChanged(
                    seekBar: SeekBar,
                    progress: Int,
                    fromUser: Boolean
                ) {
                    textViewValue.text = progress.toString()
                }
            })
        }
        customView { alertBinding.root }
        okButton {
            alertBinding.seekBar.progress.let {
                putPrefInt(preferKey, it)
                success.invoke()
            }
        }
        cancelButton()
    }
}
