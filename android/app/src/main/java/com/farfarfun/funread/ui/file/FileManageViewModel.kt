package com.farfarfun.funread.ui.file

import android.app.Application
import androidx.lifecycle.MutableLiveData
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.utils.fileOrder
import com.farfarfun.funread.utils.toastOnUi
import java.io.File

internal fun directoryFiles(parent: File?, root: File?): List<File> {
    parent ?: return emptyList()
    val files = parent.listFiles().orEmpty().asList()
        .fileOrder({ !it.isFile }, name = { it.name }, natural = false)
    return if (parent == root) files else listOf(parent) + files
}

class FileManageViewModel(application: Application) : BaseViewModel(application) {

    val rootDoc = context.getExternalFilesDir(null)?.parentFile
    var subDocs = mutableListOf<File>()
    val filesLiveData = MutableLiveData<List<File>>()

    val lastDir: File? get() = subDocs.lastOrNull() ?: rootDoc

    fun upFiles(parentFile: File?) {
        execute {
            directoryFiles(parentFile, rootDoc)
        }.onStart {
            filesLiveData.postValue(emptyList())
        }.onSuccess {
            filesLiveData.postValue(it)
        }.onError {
            context.toastOnUi(it.localizedMessage)
        }
    }

    fun delFile(file: File) {
        execute {
            file.delete()
        }.onSuccess {
            upFiles(lastDir)
        }.onError {
            context.toastOnUi(it.localizedMessage)
        }
    }

}
