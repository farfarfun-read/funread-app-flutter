package com.farfarfun.funread.ui.book.import

import androidx.lifecycle.ViewModel
import com.farfarfun.funread.R

abstract class BaseImportBookActivity<VM : ViewModel> : ImportHost<VM>() {
    private val panel get() = supportFragmentManager.findFragmentById(R.id.import_files) as? BookFileRows<*>
    protected fun showPath(path: String, parent: Boolean) { panel?.showPath(path, parent) }
    protected fun showEmpty(visible: Boolean) { panel?.showEmpty(visible) }
    protected fun showLoading(active: Boolean) { panel?.showLoading(active) }
    protected fun showCount(count: Int, total: Int) = Unit
}
