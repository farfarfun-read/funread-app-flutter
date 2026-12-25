package com.farfarfun.funread.api

import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.NativeCore

internal data class ReaderTarget(val url: String, val mode: Mode) {
    enum class Mode { TEXT, AUDIO, MANGA }
}

internal fun Book.readerTarget(): ReaderTarget {
    val mode = ReaderTarget.Mode.entries[NativeCore.readerMode(type, AppConfig.showMangaUi)]
    return ReaderTarget(bookUrl, mode)
}
