package com.farfarfun.funread.api

import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.NativeCore

internal fun matchesPageKey(keys: String?, code: Int) =
    keys != null && NativeCore.pageKey(keys.toByteArray(), code)

internal fun textPageKey(
    code: Int, prev: Boolean, next: Boolean, release: Boolean, repeat: Boolean, playing: Boolean
): Int = NativeCore.pageKeyAction(code, prev, next, AppConfig.volumeKeyPage, release, repeat,
    AppConfig.keyPageOnLongPress, playing, AppConfig.volumeKeyPageOnPlay, manga = false)

internal fun mangaPageKey(code: Int) = NativeCore.pageKeyAction(code, prev = false, next = false,
    volume = false, release = false, repeat = false, immediate = false, playing = false,
    duringPlayback = false, manga = true)
