package com.farfarfun.funread.base

import android.content.Context
import android.content.res.Configuration
import android.os.LocaleList
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.utils.getPrefInt
import com.farfarfun.funread.utils.getPrefString
import com.farfarfun.funread.utils.sysConfiguration
import java.util.*


object AppContextWrapper {

    fun wrap(context: Context, night: Boolean? = null): Context {
        val config = Configuration()
        config.setLocales(LocaleList(getSetLocale(context)))
        config.fontScale = getFontScale(context)
        if (night != null) {
            config.uiMode = if (night) Configuration.UI_MODE_NIGHT_YES else Configuration.UI_MODE_NIGHT_NO
        }
        return context.createConfigurationContext(config)
    }

    fun getFontScale(context: Context): Float {
        var fontScale = context.getPrefInt(PreferKey.fontScale) / 10f
        if (fontScale !in 0.8f..1.6f) {
            fontScale = sysConfiguration.fontScale
        }
        return fontScale
    }

    /**
     * 当前设置语言
     */
    private fun getSetLocale(context: Context): Locale {
        return when (context.getPrefString(PreferKey.language)) {
            "zh" -> Locale.SIMPLIFIED_CHINESE
            "tw" -> Locale.TRADITIONAL_CHINESE
            "en" -> Locale.ENGLISH
            else -> sysConfiguration.locales[0]
        }
    }
}
