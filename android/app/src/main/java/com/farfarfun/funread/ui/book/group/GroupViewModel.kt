package com.farfarfun.funread.ui.book.group

import android.app.Application
import com.farfarfun.funread.api.reorderShelfGroups
import com.farfarfun.funread.api.showShelfGroup
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.data.entities.BookGroup
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.ExperimentalCoroutinesApi

@OptIn(ExperimentalCoroutinesApi::class)
class GroupViewModel(application: Application) : BaseViewModel(application) {
    private val writes = IO.limitedParallelism(1)

    fun show(group: BookGroup, value: Boolean) {
        executeLazy(context = writes) { showShelfGroup(group, value) }
            .onError { context.toastOnUi(it.localizedMessage) }.start()
    }

    fun reorder(changes: Map<BookGroup, Int>) {
        executeLazy(context = writes) { reorderShelfGroups(changes) }
            .onError { context.toastOnUi(it.localizedMessage) }.start()
    }
}
