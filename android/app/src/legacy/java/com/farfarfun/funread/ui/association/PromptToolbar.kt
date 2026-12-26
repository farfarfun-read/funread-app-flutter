package com.farfarfun.funread.ui.association

import androidx.appcompat.widget.Toolbar
import com.farfarfun.funread.R
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.utils.applyTint

internal fun SourcePrompt.initMenu(toolbar: Toolbar, menu: Int, confirm: () -> Unit = {}) {
    toolbar.setOnMenuItemClickListener {
        if (it.itemId == R.id.menu_ok) confirm() else sourceAction(it.itemId)
        true
    }
    toolbar.inflateMenu(menu)
    toolbar.menu.applyTint(requireContext())
    toolbar.setBackgroundColor(primaryColor)
    toolbar.subtitle = sourceName
}
