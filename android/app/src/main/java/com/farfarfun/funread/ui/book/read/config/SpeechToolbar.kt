package com.farfarfun.funread.ui.book.read.config

import android.content.Context
import com.farfarfun.funread.R
import com.farfarfun.funread.base.drawableBytes

internal class SpeechToolbar(context: Context, editing: Boolean) {
    private val actions = if (editing) listOf(
        R.string.action_save,
        R.string.login,
        R.string.show_login_header,
        R.string.del_login_header,
        R.string.copy_source,
        R.string.paste_source,
        R.string.log,
        R.string.help
    ) else listOf(
        R.string.add,
        R.string.import_default_rule,
        R.string.import_local,
        R.string.import_on_line,
        R.string.export
    )
    private fun Context.item(id: Int) = mapOf("id" to id, "title" to getString(id))

    val settings = mapOf(
        "title" to context.getString(R.string.speak_engine),
        "action" to context.item(actions.first()),
        "icon" to context.drawableBytes(if (editing) R.drawable.ic_save else R.drawable.ic_add),
        "more" to context.getString(androidx.appcompat.R.string.abc_action_menu_overflow_description),
        "items" to actions.drop(1).map { context.item(it) }
    )

    fun accept(id: Any?, run: (Int) -> Unit) {
        if (id is Int && id in actions) run(id)
    }
}
