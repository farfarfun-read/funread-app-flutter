package com.farfarfun.funread.api

import com.farfarfun.funread.utils.lightTheme

internal fun themeBackgroundAllowed(color: Int, night: Boolean) = lightTheme(color) != night
