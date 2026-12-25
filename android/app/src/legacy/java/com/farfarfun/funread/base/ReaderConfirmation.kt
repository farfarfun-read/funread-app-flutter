package com.farfarfun.funread.base

import android.app.Dialog
import android.widget.CheckBox
import com.farfarfun.funread.R
import com.farfarfun.funread.utils.dpToPx
import androidx.fragment.app.FragmentActivity
import com.farfarfun.funread.lib.dialogs.alert

internal fun FragmentActivity.readerConfirmation(
    titleId: Int, message: String, positive: Int = android.R.string.ok,
    negative: Int = com.farfarfun.funread.R.string.no, file: OriginalFileChoice? = null,
    answer: (Boolean?) -> Unit
): Dialog = alert(titleId) {
    setMessage(message)
    val check = file?.let {
        CheckBox(this@readerConfirmation).apply {
            setText(R.string.delete_book_file)
            isChecked = it.checked
        }
    }
    if (check != null) customView {
        android.widget.LinearLayout(this@readerConfirmation).apply {
            setPadding(16.dpToPx(), 0, 16.dpToPx(), 0)
            addView(check)
        }
    }
    positiveButton(positive) {
        if (file != null && check != null) file.checked = check.isChecked
        answer(true)
    }
    if (negative != 0) negativeButton(negative) { answer(false) }
    onCancelled { answer(null) }
}
