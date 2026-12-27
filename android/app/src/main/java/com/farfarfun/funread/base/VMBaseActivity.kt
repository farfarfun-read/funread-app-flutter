package com.farfarfun.funread.base

import androidx.lifecycle.ViewModel
import androidx.annotation.IdRes
import androidx.annotation.LayoutRes

abstract class VMBaseActivity<VM : ViewModel>(
    @IdRes paneId: Int = 0,
    @LayoutRes layoutId: Int = 0,
    lightStatusIcons: Boolean = false,
    imageBg: Boolean = true
) : BaseActivity(paneId, layoutId, lightStatusIcons, imageBg) {

    protected abstract val viewModel: VM

}