package com.farfarfun.funread.base

import androidx.lifecycle.ViewModel
import androidx.annotation.IdRes
import com.farfarfun.funread.R

abstract class VMBaseActivity<VM : ViewModel>(
    @IdRes paneId: Int = R.id.fl_fragment,
    lightStatusIcons: Boolean = false,
    imageBg: Boolean = true
) : BaseActivity(paneId, lightStatusIcons, imageBg) {

    protected abstract val viewModel: VM

}