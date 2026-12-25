package com.farfarfun.funread.base

import androidx.fragment.app.FragmentActivity
import com.farfarfun.funread.R

internal fun FragmentActivity.confirmRemoval(name: String? = null, remove: () -> Unit) {
    val message = getString(R.string.sure_del) + if (name == null) "" else "\n$name"
    readerConfirmation(R.string.draw, message, R.string.yes, R.string.no) { answer ->
        if (answer == true && !isFinishing && !isDestroyed) remove()
    }
}
