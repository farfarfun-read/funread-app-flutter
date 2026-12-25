package com.farfarfun.funread.base

import androidx.fragment.app.FragmentActivity
import com.farfarfun.funread.R
import com.farfarfun.funread.help.config.LocalConfig

internal fun FragmentActivity.confirmRemoval(name: String? = null, remove: () -> Unit) {
    val message = getString(R.string.sure_del) + if (name == null) "" else "\n$name"
    readerConfirmation(R.string.draw, message, R.string.yes, R.string.no) { answer ->
        if (answer == true && !isFinishing && !isDestroyed) remove()
    }
}

internal class OriginalFileChoice(var checked: Boolean)

internal fun FragmentActivity.confirmBookRemoval(
    showFileChoice: Boolean, positive: Int = android.R.string.ok, negative: Int = R.string.no,
    remove: (Boolean) -> Unit
) {
    val file = if (showFileChoice) OriginalFileChoice(LocalConfig.deleteBookOriginal) else null
    readerConfirmation(R.string.draw, getString(R.string.sure_del), positive, negative, file) { answer ->
        if (answer == true && !isFinishing && !isDestroyed) {
            if (file != null) LocalConfig.deleteBookOriginal = file.checked
            remove(file?.checked == true)
        }
    }
}
