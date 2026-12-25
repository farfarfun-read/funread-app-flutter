package com.farfarfun.funread.base

import android.content.Context
import androidx.appcompat.app.AlertDialog
import androidx.fragment.app.FragmentManager
import com.farfarfun.funread.R
import com.farfarfun.funread.databinding.DialogCustomGroupBinding
import com.farfarfun.funread.databinding.DialogEditTextBinding
import com.farfarfun.funread.lib.dialogs.alert
import com.farfarfun.funread.utils.dpToPx
import android.view.LayoutInflater

internal fun showTextPrompt(context: Context, manager: FragmentManager, prompt: TextPrompt) {
    if (manager.isDestroyed) return prompt.onDismiss()
    val inflater = LayoutInflater.from(context)
    val group = if (prompt.customGroup) DialogCustomGroupBinding.inflate(inflater) else null
    val plain = if (group == null) DialogEditTextBinding.inflate(inflater) else null
    val input = group?.editView ?: checkNotNull(plain).editView
    if (group != null) group.textInputLayout.hint = prompt.hint else input.hint = prompt.hint
    input.setText(prompt.initial)
    if (prompt.options.isNotEmpty()) {
        input.setFilterValues(prompt.options.toMutableList())
        input.delCallBack = prompt.delete
        if (prompt.delete == null) input.dropDownHeight = 180.dpToPx()
    }
    val dialog = context.alert(prompt.title) {
        prompt.message?.let { setMessage(it) }
        customView { group?.root ?: checkNotNull(plain).root }
        okButton { prompt.submit(input.text.toString(), group?.swAddGroup?.isChecked == true) }
        prompt.cancel?.let { negativeButton(it) { prompt.onCancel() } }
        prompt.extra?.let { neutralButton(it.first) }
        onDismiss { prompt.onDismiss() }
    }
    prompt.extra?.let { (label, action) ->
        dialog.getButton(AlertDialog.BUTTON_NEUTRAL)?.setOnClickListener {
            if (label == R.string.select_file) dialog.dismiss()
            action()
        }
    }
}
