package com.farfarfun.funread.ui.book.read.page

import com.google.android.material.snackbar.Snackbar

internal class PageNotice(private val reader: ReadView) {
    private var boundaryBar: Snackbar? = null

    operator fun invoke(label: Int?) {
        when {
            label == null -> boundaryBar?.dismiss()
            boundaryBar?.isShown != true -> {
                boundaryBar = Snackbar.make(reader, label, Snackbar.LENGTH_SHORT).also { it.show() }
            }
        }
    }
}
