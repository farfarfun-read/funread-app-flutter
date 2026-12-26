package com.farfarfun.funread.ui.login

import android.text.InputType
import com.farfarfun.funread.R
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.utils.applyTint
import androidx.core.view.setPadding
import com.farfarfun.funread.data.entities.rule.RowUi
import com.farfarfun.funread.data.entities.rule.applyTo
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
        binding.toolBar.apply {
            setBackgroundColor(context.primaryColor)
            title = context.getString(R.string.login_source, dialog.source?.getTag())
            inflateMenu(R.menu.source_login)
            menu.applyTint(context)
            setOnMenuItemClickListener { item ->
                when (item.itemId) {
                    R.id.menu_ok -> dialog.applyFields(null, values())
                    R.id.menu_show_login_header -> dialog.menu("header")
                    R.id.menu_del_login_header -> dialog.menu("remove")
                    R.id.menu_log -> dialog.menu("log")
                    else -> return@setOnMenuItemClickListener false
                }
                true
            }
        }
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
                    row.style().applyTo(button.root)
                    button.root.id = index + 1000
                    button.textView.text = row.name
                    button.textView.setPadding(16.dpToPx())
                    button.root.setOnClickListener { dialog.applyFields(index, values()) }
                }
            }
        }
    }

    private fun values() = inputs.map { it?.editText?.text?.toString() }
}
