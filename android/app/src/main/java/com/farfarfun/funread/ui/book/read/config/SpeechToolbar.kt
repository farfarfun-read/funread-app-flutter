package com.farfarfun.funread.ui.book.read.config

import android.content.Context
import com.farfarfun.funread.R
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.ui.book.read.commands

// Both variants use the same localized command ids, titles and order.
internal class SpeechToolbar(context: Context, editing: Boolean) {
    private val commands = context.commands(if (editing) R.menu.speak_engine_edit else R.menu.speak_engine)
        .filter { it.visible }
    private val primary = commands.first { it.id == if (editing) R.id.menu_save else R.id.menu_add }
    val settings = mapOf(
        "title" to context.getString(R.string.speak_engine),
        "action" to primary.data(),
        "icon" to context.drawableBytes(if (editing) R.drawable.ic_save else R.drawable.ic_add),
        "more" to context.getString(androidx.appcompat.R.string.abc_action_menu_overflow_description),
        "items" to commands.filter { it.id != primary.id }.map { it.data() }
    )

    fun accept(id: Any?, run: (Int) -> Unit) {
        if (id is Int && commands.any { it.id == id }) run(id)
    }
}
