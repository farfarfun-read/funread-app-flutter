package com.farfarfun.funread.ui.book.manage

import com.farfarfun.funread.R

class BookshelfManageActivity : BookshelfManageHost() {
    override fun initSearchView() = Unit
    override fun upTitle() = adapter.updateHint(getString(R.string.screen) + " • " + viewModel.groupName)
    override fun upMenu() = adapter.updateGroups()
}
