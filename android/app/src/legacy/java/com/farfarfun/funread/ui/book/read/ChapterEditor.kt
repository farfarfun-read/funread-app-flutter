package com.farfarfun.funread.ui.book.read

import androidx.appcompat.widget.Toolbar
import android.widget.EditText
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.utils.applyTint
import com.farfarfun.funread.R
import com.farfarfun.funread.databinding.DialogEditTextBinding
import com.farfarfun.funread.lib.dialogs.alert

class ChapterEditor(private val field: EditText, private val toolbar: Toolbar) {
    companion object {
        fun attach(dialog: ContentEditDialog): ChapterEditor {
            val toolbar = dialog.binding.toolBar
            toolbar.setBackgroundColor(dialog.primaryColor)
            toolbar.title = dialog.chapterTitle
            toolbar.setOnClickListener { dialog.requestTitleEdit() }
            toolbar.inflateMenu(R.menu.content_edit)
            toolbar.menu.applyTint(dialog.requireContext())
            toolbar.setOnMenuItemClickListener { dialog.action(it.itemId); true }
            return ChapterEditor(dialog.binding.contentView, toolbar)
        }
    }

    fun loading(dialog: ContentEditDialog, value: Boolean) {
        if (value) dialog.binding.rlLoading.visible() else dialog.binding.rlLoading.gone()
    }

    fun updateTitle(value: String) {
        toolbar.title = value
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
