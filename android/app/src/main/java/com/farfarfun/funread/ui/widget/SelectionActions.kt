package com.farfarfun.funread.ui.widget

interface SelectionActions {
    fun selectAll(selectAll: Boolean)
    fun revertSelection()
    fun onClickSelectBarMainAction() {}
}
