package com.farfarfun.funread.utils

import androidx.core.graphics.ColorUtils

internal fun lightTheme(color: Int) = ColorUtils.calculateLuminance(color) >= 0.5
