package com.farfarfun.funread.ui.book.read

import android.widget.EditText
import com.farfarfun.funread.R
import com.farfarfun.funread.databinding.DialogEditTextBinding
import com.farfarfun.funread.lib.dialogs.alert

class ChapterEditor(private val field: EditText) {
    companion object {
        fun attach(dialog: ContentEditDialog) = ChapterEditor(dialog.binding.contentView)
    }

    val text get() = field.text?.toString()

    fun editTitle(dialog: ContentEditDialog, title: String, save: (String) -> Unit) {
        dialog.alert {
            setTitle(R.string.edit)
            val binding = DialogEditTextBinding.inflate(dialog.layoutInflater)
            binding.editView.setText(title)
            setCustomView(binding.root)
            okButton { save(binding.editView.text.toString()) }
        }
    }

    fun display(value: String, position: Int) {
        field.setText(value)
        field.post {
            val layout = field.layout ?: return@post
            field.scrollTo(0, layout.getLineTop(layout.getLineForOffset(position)))
        }
    }
}
