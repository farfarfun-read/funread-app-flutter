package com.farfarfun.funread.api

import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.help.book.isAudio
import com.farfarfun.funread.help.book.isImage
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.NativeCore

internal data class ReaderTarget(val url: String, val mode: Mode) {
    enum class Mode { TEXT, AUDIO, MANGA }
}

internal fun Book.readerTarget(): ReaderTarget {
    val mode = when {
        NativeCore.available -> ReaderTarget.Mode.entries[NativeCore.readerMode(type, AppConfig.showMangaUi)]
        isAudio -> ReaderTarget.Mode.AUDIO
        !isLocal && isImage && AppConfig.showMangaUi -> ReaderTarget.Mode.MANGA
        else -> ReaderTarget.Mode.TEXT
    }
    return ReaderTarget(bookUrl, mode)
}
