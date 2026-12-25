package com.farfarfun.funread.base

import android.app.Dialog
import androidx.fragment.app.FragmentActivity
import com.farfarfun.funread.lib.dialogs.alert

internal fun FragmentActivity.readerConfirmation(
    titleId: Int, message: String, positive: Int = android.R.string.ok, answer: (Boolean?) -> Unit
): Dialog = alert(titleId) {
    setMessage(message)
    positiveButton(positive) { answer(true) }
    noButton { answer(false) }
    onCancelled { answer(null) }
}
