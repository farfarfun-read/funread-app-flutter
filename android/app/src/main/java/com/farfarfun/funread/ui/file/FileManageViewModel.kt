package com.farfarfun.funread.ui.file

import android.app.Application
import androidx.lifecycle.MutableLiveData
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.utils.fileOrder
import com.farfarfun.funread.utils.toastOnUi
import java.io.File

class FileManageViewModel(application: Application) : BaseViewModel(application) {

    val rootDoc = context.getExternalFilesDir(null)?.parentFile
    var subDocs = mutableListOf<File>()
    val filesLiveData = MutableLiveData<List<File>>()

    val lastDir: File? get() = subDocs.lastOrNull() ?: rootDoc

    internal fun filesIn(parentFile: File?): List<File> {
        parentFile ?: return emptyList()
        val files = parentFile.listFiles().orEmpty().asList()
            .fileOrder({ !it.isFile }, name = { it.name }, natural = false)
        return if (parentFile == rootDoc) files else listOf(parentFile) + files
    }

    fun upFiles(parentFile: File?) {
        execute {
            filesIn(parentFile)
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
