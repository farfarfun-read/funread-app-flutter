package com.farfarfun.funread.ui.welcome

import com.farfarfun.funread.databinding.ActivityWelcomeBinding
import com.farfarfun.funread.lib.theme.accentColor
import com.farfarfun.funread.utils.applyNavigationBarMargin
import com.farfarfun.funread.utils.visible

internal fun WelcomeActivity.showWelcome(binding: ActivityWelcomeBinding, text: Boolean, icon: Boolean) {
    binding.vwTitleLine.setBackgroundColor(accentColor)
    binding.tvSlogan.applyNavigationBarMargin(withInitialMargin = true)
    binding.tvFunread.visible(text)
    binding.tvSlogan.visible(text)
    binding.ivBook.visible(icon)
}
