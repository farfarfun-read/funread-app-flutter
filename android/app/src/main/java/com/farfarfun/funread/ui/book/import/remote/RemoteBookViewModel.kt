package com.farfarfun.funread.ui.book.import.remote

import android.app.Application
import androidx.lifecycle.MutableLiveData
import androidx.lifecycle.viewModelScope
import com.farfarfun.funread.api.ImportRows
import com.farfarfun.funread.api.ImportServer
import com.farfarfun.funread.api.SourceRequests
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.remote.RemoteBook
import com.farfarfun.funread.utils.fileOrder
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class RemoteBookViewModel(application: Application) : BaseViewModel(application) {
    @Volatile var sortKey = RemoteBookSort.Default
    @Volatile var sortAscending = false
    val dirList = arrayListOf<RemoteBook>()
    val permissionDenialLiveData = MutableLiveData<Int>()
    val loading = MutableLiveData(false)
    private val listing = SourceRequests()
    private var fetching = false
    private var writing: Job? = null
    private var directory = 0L
    private var server: ImportServer? = null
    val isDefaultWebdav get() = server?.isDefault == true

    private val rows = ImportRows<RemoteBook> { list, query ->
        val byName = sortKey == RemoteBookSort.Name
        list.fileOrder(
            directory = { it.isDir },
            key = { if (byName) 0L else it.lastModify },
            descending = !sortAscending,
            name = { it.filename },
            query = query,
            sortByName = byName
        )
    }
    val dataFlow = rows.data

    interface DataCallback {
        fun setItems(remoteFiles: List<RemoteBook>)
    }

    var dataCallback: DataCallback? = null
        private set

    private fun beginListing() {
        directory++
        rows.replace(emptyList())
        dataCallback = object : DataCallback {
            override fun setItems(remoteFiles: List<RemoteBook>) {
                if (dataCallback === this) rows.replace(remoteFiles)
            }
        }
        fetching = true
        loading.value = true
    }

    private fun finishListing() {
        fetching = false
        loading.value = writing?.isActive == true
    }

    fun initData(onSuccess: () -> Unit) {
        val previous = server
        server = null
        beginListing()
        listing.start(viewModelScope, { ImportServer.open() }) { result ->
            finishListing()
            result.onSuccess {
                if (!it.sameRoot(previous)) dirList.clear()
                server = it
                onSuccess()
            }.onFailure {
                dirList.clear()
                context.toastOnUi("初始化webDav出错:${it.localizedMessage}")
            }
        }
    }

    fun loadRemoteBookList(path: String?) {
        val selected = server ?: return
        beginListing()
        val callback = dataCallback
        listing.start(viewModelScope, { selected.files(path) }) { result ->
            finishListing()
            result.onSuccess { callback?.setItems(it) }.onFailure {
                AppLog.put("获取webDav书籍出错\n${it.localizedMessage}", it)
                context.toastOnUi("获取webDav书籍出错\n${it.localizedMessage}")
            }
        }
    }

    fun addToBookshelf(remoteBooks: Set<RemoteBook>, replace: Boolean = false, done: (Set<RemoteBook>) -> Unit) {
        val selected = server ?: return
        if (writing?.isActive == true || remoteBooks.isEmpty()) return
        if (remoteBooks.any { file -> rows.rows.none { it === file } }) return
        val before = directory
        val storage = AppConfig.defaultBookTreeUri
        val completed = mutableSetOf<RemoteBook>()
        loading.value = true
        writing = viewModelScope.launch {
            try {
                withContext(IO) {
                    var failure: Exception? = null
                    for (file in remoteBooks) {
                        ensureActive()
                        try {
                            selected.addFile(file, replace, storage)
                            completed.add(file)
                        } catch (error: Exception) {
                            ensureActive()
                            if (error is SecurityException) throw error
                            if (failure == null) failure = error
                        }
                    }
                    failure?.let { throw it }
                }
            } catch (error: Exception) {
                ensureActive()
                AppLog.put("导入出错\n${error.localizedMessage}", error)
                if (before == directory) {
                    context.toastOnUi("导入出错\n${error.localizedMessage}")
                    if (error is SecurityException) permissionDenialLiveData.value = 1
                }
            } finally {
                loading.value = fetching
            }
            if (before == directory) done(completed)
        }
    }

    fun refresh() = rows.filter()
    fun updateCallBackFlow(filterKey: String?) = rows.filter(filterKey)
}
