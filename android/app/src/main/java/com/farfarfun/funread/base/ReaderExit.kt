package com.farfarfun.funread.base

import android.app.Activity
import androidx.fragment.app.FragmentActivity
import com.farfarfun.funread.R
import com.farfarfun.funread.api.ExitAction
import com.farfarfun.funread.api.ExitEvent
import com.farfarfun.funread.api.readerExit
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.help.book.removeType
import com.farfarfun.funread.help.config.AppConfig
import kotlin.reflect.KMutableProperty0

internal fun FragmentActivity.finishReader(
    current: () -> Book?, shelved: KMutableProperty0<Boolean>, remove: (() -> Unit) -> Unit, close: () -> Unit
) {
    val book = current() ?: return close()
    fun dispatch(event: ExitEvent) {
        if (current() !== book) return
        when (readerExit(shelved.get(), AppConfig.showAddToShelfAlert, event)) {
            ExitAction.STAY -> Unit
            ExitAction.CLOSE -> close()
            ExitAction.REMOVE -> remove(close)
            ExitAction.SAVE -> {
                book.removeType(BookType.notShelf)
                book.save()
                shelved.set(true)
                setResult(Activity.RESULT_OK)
            }
            ExitAction.ASK -> readerConfirmation(R.string.add_to_bookshelf,
                getString(R.string.check_add_bookshelf, book.name)) { answer ->
                dispatch(when (answer) {
                    true -> ExitEvent.ACCEPT
                    false -> ExitEvent.DECLINE
                    null -> ExitEvent.CANCEL
                })
            }
        }
    }
    dispatch(ExitEvent.REQUEST)
}
