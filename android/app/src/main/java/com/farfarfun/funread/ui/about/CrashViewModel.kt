package com.farfarfun.funread.ui.about

import android.app.Application
import android.net.Uri
import androidx.lifecycle.MutableLiveData
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.FileUtils
import com.farfarfun.funread.utils.delete
import com.farfarfun.funread.utils.find
import com.farfarfun.funread.utils.getFile
import com.farfarfun.funread.utils.list
import com.farfarfun.funread.utils.toastOnUi
import java.io.FileFilter

class CrashViewModel(application: Application) : BaseViewModel(application) {

    val logLiveData = MutableLiveData<List<FileDoc>>()

    fun initData() {
        execute {
            val list = arrayListOf<FileDoc>()
            context.externalCacheDir
                ?.getFile("crash")
                ?.listFiles(FileFilter { it.isFile })
                ?.forEach {
                    list.add(FileDoc.fromFile(it))
                }
            val backupPath = AppConfig.backupPath
            if (!backupPath.isNullOrEmpty()) {
                val uri = Uri.parse(backupPath)
                FileDoc.fromUri(uri, true)
                    .find("crash")
                    ?.list {
                        !it.isDir
                    }?.let {
                        list.addAll(it)
                    }
            }
            return@execute list.sortedByDescending { it.name }.distinctBy { it.name }
        }.onSuccess {
            logLiveData.postValue(it)
        }
    }

    fun readFile(fileDoc: FileDoc, success: (String) -> Unit) {
        execute {
            String(fileDoc.readBytes())
        }.onSuccess {
            success.invoke(it)
        }.onError {
            context.toastOnUi(it.localizedMessage)
        }
    }

    fun clearCrashLog() {
        execute {
            context.externalCacheDir
                ?.getFile("crash")
                ?.let {
                    FileUtils.delete(it, false)
                }
            val backupPath = AppConfig.backupPath
            if (!backupPath.isNullOrEmpty()) {
                val uri = Uri.parse(backupPath)
                FileDoc.fromUri(uri, true)
                    .find("crash")
                    ?.delete()
            }
        }.onError {
            context.toastOnUi(it.localizedMessage)
        }.onFinally {
            initData()
        }
    }

}
