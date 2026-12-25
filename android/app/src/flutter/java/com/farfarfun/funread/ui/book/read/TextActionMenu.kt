package com.farfarfun.funread.ui.book.read

import android.annotation.SuppressLint
import android.view.View
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.getPrefBoolean

@SuppressLint("RestrictedApi")
class TextActionMenu(private val host: ReadBookActivity, callBack: CallBack) {
    private val actions by lazy { TextActions(host, callBack) }
    private val menu get() = checkNotNull(host.findViewById<ReadMenu>(R.id.read_menu))
    private val expanded get() = host.getPrefBoolean(PreferKey.expandTextMenu)

    fun upMenu() = menu.updateExpansion(expanded)

    fun dismiss() = menu.dismissPopup(image = false)

    @Suppress("UNUSED_PARAMETER")
    fun show(view: View, windowHeight: Int, startX: Int, startTopY: Int, startBottomY: Int, endX: Int, endBottomY: Int) {
        val anchor = NativeCore.selectionAnchor(expanded, startTopY, startBottomY, endBottomY)
        val items = actions.menuItems
        menu.showPopup(
            items.map { it.title.toString() }, if (anchor == 2) endX else startX,
            when (anchor) { 0 -> startTopY; 1 -> startBottomY; else -> endBottomY },
            above = anchor == 0, expanded = expanded, hold = actions::toggleSpeech
        ) { actions.run(items[it]) }
    }

    interface CallBack {
        val selectedText: String

        fun onMenuItemSelected(itemId: Int): Boolean

        fun onMenuActionFinally()
    }
}
