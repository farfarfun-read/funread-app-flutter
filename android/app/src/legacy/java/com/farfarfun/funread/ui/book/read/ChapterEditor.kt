package com.farfarfun.funread.ui.book.read

import android.widget.EditText

class ChapterEditor(private val field: EditText) {
    companion object {
        fun attach(dialog: ContentEditDialog) = ChapterEditor(dialog.binding.contentView)
    }

    val text get() = field.text?.toString()

    fun display(value: String, position: Int) {
        field.setText(value)
        field.post {
            val layout = field.layout ?: return@post
            field.scrollTo(0, layout.getLineTop(layout.getLineForOffset(position)))
        }
    }
}
