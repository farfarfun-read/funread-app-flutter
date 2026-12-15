package com.farfarfun.funread.base

import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.ReadBook

internal enum class CharsetSetting(val hint: String) {
    Reader("charset"), Export("charset name");

    var value: String
        get() = when (this) {
            Reader -> ReadBook.book?.charset.orEmpty()
            Export -> AppConfig.exportCharset
        }
        set(value) {
            when (this) {
                Reader -> ReadBook.setCharset(value)
                Export -> AppConfig.exportCharset = value
            }
        }
}
