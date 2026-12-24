package com.farfarfun.funread.api

import com.farfarfun.funread.help.config.AppConfig
import android.view.KeyEvent

internal fun matchesPageKey(keys: String?, code: Int) =
    code != KeyEvent.KEYCODE_UNKNOWN && keys?.split(",")?.contains(code.toString()) == true

internal fun textPageKey(
    code: Int, prev: Boolean, next: Boolean, release: Boolean, repeat: Boolean, playing: Boolean
): Int {
    val volume = mangaPageKey(code) != 0 && AppConfig.volumeKeyPage && (AppConfig.volumeKeyPageOnPlay || !playing)
    if (release) return if (volume) 4 else 0
    val direction = when {
        prev -> -1
        next -> 1
        volume -> mangaPageKey(code)
        code == KeyEvent.KEYCODE_PAGE_UP -> -1
        code == KeyEvent.KEYCODE_PAGE_DOWN || code == KeyEvent.KEYCODE_SPACE -> 1
        else -> return 0
    }
    return when {
        AppConfig.keyPageOnLongPress -> direction
        repeat -> 3
        else -> direction * 2
    }
}

internal fun mangaPageKey(code: Int) = when (code) {
    KeyEvent.KEYCODE_VOLUME_UP -> -1
    KeyEvent.KEYCODE_VOLUME_DOWN -> 1
    else -> 0
}
