package com.farfarfun.funread.ui.book.read

import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.utils.getPrefBoolean

class TextActionMenu(private val host: ReadBookActivity, callBack: TextActionCallback) {
    private val actions by lazy { TextActions(host, callBack) }
    private val menu get() = host.readMenu
    private val expanded get() = host.getPrefBoolean(PreferKey.expandTextMenu)

    fun upMenu() = menu.updateExpansion(expanded)

    fun dismiss() = menu.dismissPopup(image = false)

    fun show() {
        val items = actions.menuItems
        menu.showPopup(items.map { it.title }, expanded, hold = actions::toggleSpeech) { actions.run(items[it]) }
    }
}
