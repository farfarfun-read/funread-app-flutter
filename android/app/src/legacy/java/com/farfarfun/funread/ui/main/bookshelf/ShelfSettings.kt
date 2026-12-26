package com.farfarfun.funread.ui.main.bookshelf

import com.farfarfun.funread.R
import androidx.core.view.indices
import androidx.fragment.app.activityViewModels
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.databinding.DialogBookshelfConfigBinding
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.dialogs.alert
import com.farfarfun.funread.utils.checkByIndex
import com.farfarfun.funread.utils.getCheckedIndex
import com.farfarfun.funread.utils.postEvent

internal fun BaseBookshelfFragment.showShelfSettings() {
    val pools by activityViewModels<ShelfViewPools>()
    alert(titleResource = R.string.bookshelf_layout) {
        var bookshelfLayout = AppConfig.bookshelfLayout
        var bookshelfSort = AppConfig.bookshelfSort
        val alertBinding =
            DialogBookshelfConfigBinding.inflate(layoutInflater)
                .apply {
                    if (AppConfig.bookGroupStyle !in 0..<spGroupStyle.count) {
                        AppConfig.bookGroupStyle = 0
                    }
                    if (bookshelfLayout !in rgLayout.indices) {
                        bookshelfLayout = 0
                        AppConfig.bookshelfLayout = 0
                    }
                    if (bookshelfSort !in rgSort.indices) {
                        bookshelfSort = 0
                        AppConfig.bookshelfSort = 0
                    }
                    spGroupStyle.setSelection(AppConfig.bookGroupStyle)
                    swShowUnread.isChecked = AppConfig.showUnread
                    swShowLastUpdateTime.isChecked = AppConfig.showLastUpdateTime
                    swShowWaitUpBooks.isChecked = AppConfig.showWaitUpCount
                    swShowBookshelfFastScroller.isChecked = AppConfig.showBookshelfFastScroller
                    rgLayout.checkByIndex(bookshelfLayout)
                    rgSort.checkByIndex(bookshelfSort)
                }
        customView { alertBinding.root }
        okButton {
            alertBinding.apply {
                var notifyMain = false
                var recreate = false
                if (AppConfig.bookGroupStyle != spGroupStyle.selectedItemPosition) {
                    AppConfig.bookGroupStyle = spGroupStyle.selectedItemPosition
                    notifyMain = true
                }
                if (AppConfig.showUnread != swShowUnread.isChecked) {
                    AppConfig.showUnread = swShowUnread.isChecked
                    postEvent(EventBus.BOOKSHELF_REFRESH, "")
                }
                if (AppConfig.showLastUpdateTime != swShowLastUpdateTime.isChecked) {
                    AppConfig.showLastUpdateTime = swShowLastUpdateTime.isChecked
                    postEvent(EventBus.BOOKSHELF_REFRESH, "")
                }
                if (AppConfig.showWaitUpCount != swShowWaitUpBooks.isChecked) {
                    AppConfig.showWaitUpCount = swShowWaitUpBooks.isChecked
                    activityViewModel.postUpBooksLiveData(true)
                }
                if (AppConfig.showBookshelfFastScroller != swShowBookshelfFastScroller.isChecked) {
                    AppConfig.showBookshelfFastScroller = swShowBookshelfFastScroller.isChecked
                    postEvent(EventBus.BOOKSHELF_REFRESH, "")
                }
                if (bookshelfSort != rgSort.getCheckedIndex()) {
                    AppConfig.bookshelfSort = rgSort.getCheckedIndex()
                    upSort()
                }
                if (bookshelfLayout != rgLayout.getCheckedIndex()) {
                    AppConfig.bookshelfLayout = rgLayout.getCheckedIndex()
                    if (AppConfig.bookshelfLayout == 0) {
                        pools.grid.clear()
                    } else {
                        pools.list.clear()
                    }
                    recreate = true
                }
                if (recreate) {
                    postEvent(EventBus.RECREATE, "")
                } else if (notifyMain) {
                    postEvent(EventBus.NOTIFY_MAIN, false)
                }
            }
        }
        cancelButton()
    }
}
