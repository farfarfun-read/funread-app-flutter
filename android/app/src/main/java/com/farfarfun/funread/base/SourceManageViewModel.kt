package com.farfarfun.funread.base

import android.app.Application
import com.farfarfun.funread.api.GroupList
import com.farfarfun.funread.api.changeGroup
import com.farfarfun.funread.api.sourceGroups
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.Dispatchers.IO

abstract class SourceManageViewModel internal constructor(
    application: Application, private val list: GroupList
) : BaseViewModel(application) {
    protected val writes = IO.limitedParallelism(1)

    protected fun write(block: () -> Unit) {
        executeLazy(context = writes) { block() }
            .onError { context.toastOnUi(it.localizedMessage ?: it.toString()) }.start()
    }

    fun groups() = sourceGroups(list)
    fun addGroup(name: String) = write { changeGroup(list, null, name) }
    fun upGroup(old: String, name: String?) = write { changeGroup(list, old, name) }
    fun delGroup(group: String) = upGroup(group, null)
}
