package com.farfarfun.funread.ui.association

import com.farfarfun.funread.R
import com.farfarfun.funread.base.drawableBytes

internal fun SourcePrompt.toolbar(verification: Boolean) = with(requireContext()) {
    fun item(id: Int) = mapOf("id" to id, "title" to getString(id))
    buildMap<String, Any> {
        put("title", if (verification) getString(R.string.input_verification_code) else "跳转确认")
        put("subtitle", sourceName)
        put("more", getString(androidx.appcompat.R.string.abc_action_menu_overflow_description))
        put("items", listOf(item(R.string.disable_source), item(R.string.delete_source)))
        if (verification) {
            put("action", item(R.string.ok))
            put("icon", drawableBytes(R.drawable.ic_check))
        }
    }
}
