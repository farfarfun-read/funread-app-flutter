package com.farfarfun.funread.base

import androidx.fragment.app.FragmentActivity
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.databinding.DialogEditTextBinding
import com.farfarfun.funread.lib.dialogs.alert
import com.farfarfun.funread.lib.dialogs.selector

internal fun FragmentActivity.chooseOption(title: Int, items: List<String>, select: (Int) -> Unit) {
    selector(title, items) { _, index -> select(index) }
}

internal fun FragmentActivity.chooseCharset(setting: CharsetSetting) {
    alert(R.string.set_charset) {
        val field = DialogEditTextBinding.inflate(layoutInflater)
        field.editView.hint = setting.hint
        field.editView.setFilterValues(AppConst.charsets)
        field.editView.setText(setting.value)
        customView { field.root }
        okButton { setting.value = field.editView.text.toString() }
        cancelButton()
    }
}
