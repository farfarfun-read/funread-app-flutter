package com.farfarfun.funread.ui.login

import android.text.InputType
import androidx.core.view.setPadding
import com.farfarfun.funread.data.entities.rule.RowUi
import com.farfarfun.funread.databinding.ItemFilletTextBinding
import com.farfarfun.funread.databinding.ItemSourceEditBinding
import com.farfarfun.funread.utils.dpToPx

internal class LoginFields(private val dialog: SourceLoginDialog) {
    companion object {
        fun attach(dialog: SourceLoginDialog) = LoginFields(dialog)
    }

    private val inputs = arrayOfNulls<ItemSourceEditBinding>(dialog.rows.size)

    init {
        val binding = dialog.binding
        val saved = dialog.source?.getLoginInfoMap()
        dialog.rows.forEachIndexed { index, row ->
            when (row.type) {
                RowUi.Type.text, RowUi.Type.password -> {
                    val input = ItemSourceEditBinding.inflate(dialog.layoutInflater, binding.root, false)
                    inputs[index] = input
                    binding.flexbox.addView(input.root)
                    input.root.id = index + 1000
                    input.textInputLayout.hint = row.name
                    if (row.type == RowUi.Type.password) {
                        input.editText.inputType = InputType.TYPE_TEXT_VARIATION_PASSWORD or InputType.TYPE_CLASS_TEXT
                    }
                    input.editText.setText(saved?.get(row.name))
                }
                RowUi.Type.button -> {
                    val button = ItemFilletTextBinding.inflate(dialog.layoutInflater, binding.root, false)
                    binding.flexbox.addView(button.root)
                    row.style().apply(button.root)
                    button.root.id = index + 1000
                    button.textView.text = row.name
                    button.textView.setPadding(16.dpToPx())
                    button.root.setOnClickListener { dialog.applyFields(index, values()) }
                }
            }
        }
    }

    private fun values() = inputs.map { it?.editText?.text?.toString() }

    fun submit() = dialog.applyFields(null, values())
}
