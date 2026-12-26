package com.farfarfun.funread.ui.association

import com.farfarfun.funread.R
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.ui.book.read.commands

internal fun SourcePrompt.toolbar(verification: Boolean) = with(requireContext()) {
    val menu = commands(if (verification) R.menu.verification_code else R.menu.open_url_confirm)
    buildMap<String, Any> {
        put("title", if (verification) getString(R.string.input_verification_code) else "跳转确认")
        put("subtitle", sourceName)
        put("more", getString(androidx.appcompat.R.string.abc_action_menu_overflow_description))
        put("items", menu.filter { it.id != R.id.menu_ok }.map { it.data() })
        if (verification) {
            put("action", menu.first { it.id == R.id.menu_ok }.data())
            put("icon", drawableBytes(R.drawable.ic_check))
        }
    }
}
