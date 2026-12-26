package com.farfarfun.funread.ui.book.read.page

import com.farfarfun.funread.R
import com.farfarfun.funread.ui.book.read.ReaderSurface
import com.farfarfun.funread.utils.activity

internal class PageNotice(private val reader: ReadView) {
    operator fun invoke(label: Int?) {
        val surface = reader.activity?.supportFragmentManager?.findFragmentById(R.id.read_view) as? ReaderSurface
        surface?.notice(label?.let { reader.context.getString(it) })
    }
}
