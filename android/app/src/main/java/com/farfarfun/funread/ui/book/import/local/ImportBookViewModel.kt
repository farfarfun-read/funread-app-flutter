package com.farfarfun.funread.ui.book.import.local

import android.app.Application
import androidx.lifecycle.MutableLiveData
import androidx.lifecycle.viewModelScope
import com.farfarfun.funread.api.ImportRows
import com.farfarfun.funread.api.deleteLocalFiles
import com.farfarfun.funread.api.importFolder
import com.farfarfun.funread.api.importLocalFiles
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.fileOrder
import com.farfarfun.funread.utils.getPrefInt
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class ImportBookViewModel(application: Application) : BaseViewModel(application) {
    var rootDoc: FileDoc? = null
    val subDocs = arrayListOf<FileDoc>()
    @Volatile var sort = context.getPrefInt(PreferKey.localBookImportSort)
    private val rows = ImportRows<ImportBook> { docs, query ->
        val mode = sort
        docs.fileOrder(query = query, directory = { it.isDir }, name = { it.name },
            key = { when (mode) {
                2 -> -it.lastModified
                1 -> -it.size
                else -> 0L
            } })
    }
    val dataFlow = rows.data
    val loading = MutableLiveData(false)
    private var listing: Job? = null
    private var writing: Job? = null

    fun clearFolder() {
        listing?.cancel()
        listing = null
        loading.value = false
        rootDoc = null
        subDocs.clear()
        rows.replace(emptyList())
    }

    fun loadDoc(fileDoc: FileDoc, scan: Boolean = false) {
        listing?.cancel()
        rows.replace(emptyList())
        listing = viewModelScope.launch {
            loading.value = true
            try {
                importFolder(fileDoc, scan).collect { batch ->
                    ensureActive()
                    rows.replace(rows.rows + batch)
                }
            } catch (error: Exception) {
                ensureActive()
                val message = if (scan) "扫描文件夹出错" else "获取文件列表出错"
                context.toastOnUi("$message\n${error.localizedMessage}")
            } finally {
                if (isActive) loading.value = false
            }
        }
    }

    fun refresh() = rows.filter()
    fun updateCallBackFlow(filterKey: String?) = rows.filter(filterKey)

    fun addToBookshelf(batch: Set<ImportBook>, done: (Set<ImportBook>) -> Unit) = write(batch, false, done)

    fun deleteDoc(batch: Set<ImportBook>, done: (Set<ImportBook>) -> Unit) = write(batch, true, done)

    private fun write(batch: Set<ImportBook>, delete: Boolean, done: (Set<ImportBook>) -> Unit) {
        if (writing?.isActive == true || batch.isEmpty()) return
        val files = batch.map { it.file }
        val directory = listing
        writing = viewModelScope.launch {
            val completed = withContext(IO) {
                if (delete) deleteLocalFiles(files) else importLocalFiles(files)
            }
            val changed = batch.filterTo(hashSetOf()) { it.file.uri in completed }
            if (directory !== listing) return@launch
            if (delete) {
                rows.replace(rows.rows.filterNot { it.file.uri in completed })
                if (completed.size < batch.size) context.toastOnUi("删除失败 ${batch.size - completed.size} 个文件")
            } else {
                context.toastOnUi(when (completed.size) {
                    0 -> "添加书架失败，请尝试重新选择文件夹"
                    batch.size -> "添加书架成功"
                    else -> "添加成功 ${completed.size} 本，失败 ${batch.size - completed.size} 本"
                })
            }
            done(changed)
        }
    }
}
