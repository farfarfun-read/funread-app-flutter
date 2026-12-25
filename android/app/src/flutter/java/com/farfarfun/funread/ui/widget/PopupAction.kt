package com.farfarfun.funread.ui.widget

import android.view.View
import com.farfarfun.funread.R
import com.farfarfun.funread.lib.dialogs.SelectItem
import com.farfarfun.funread.ui.book.read.ReadBookActivity
import com.farfarfun.funread.ui.book.read.ReadMenu

class PopupAction(private val host: ReadBookActivity) {
    private val menu get() = checkNotNull(host.findViewById<ReadMenu>(R.id.read_menu))
    private var items = emptyList<SelectItem<String>>()
    var onActionClick: ((String) -> Unit)? = null

    fun setItems(items: List<SelectItem<String>>) {
        this.items = items
    }

    @Suppress("UNUSED_PARAMETER")
    fun showImage(view: View, windowHeight: Int, x: Int, y: Int) {
        val options = items
        menu.showPopup(options.map { it.title }, x, y, above = true, expanded = true) {
            onActionClick?.invoke(options[it].value)
        }
    }

    fun dismiss() = menu.dismissPopup(image = true)
}
