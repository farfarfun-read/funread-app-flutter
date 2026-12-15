package com.farfarfun.funread.base

import androidx.fragment.app.FragmentActivity
import com.farfarfun.funread.lib.dialogs.selector

internal fun FragmentActivity.chooseOption(title: Int, items: List<String>, select: (Int) -> Unit) {
    selector(title, items) { _, index -> select(index) }
}
