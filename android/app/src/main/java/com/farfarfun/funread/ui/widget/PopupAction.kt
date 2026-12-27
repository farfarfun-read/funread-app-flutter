package com.farfarfun.funread.ui.widget

import com.farfarfun.funread.lib.dialogs.SelectItem
import com.farfarfun.funread.ui.book.read.ReadBookActivity

class PopupAction(private val host: ReadBookActivity) {
    private val menu get() = host.readMenu
    private var items = emptyList<SelectItem<String>>()
    var onActionClick: ((String) -> Unit)? = null

    fun setItems(items: List<SelectItem<String>>) {
        this.items = items
    }

    fun showImage(x: Int, y: Int) {
        val options = items
        menu.showPopup(options.map { it.title }, expanded = true, image = listOf(x, y)) {
            onActionClick?.invoke(options[it].value)
        }
    }

    fun dismiss() = menu.dismissPopup(image = true)
}
