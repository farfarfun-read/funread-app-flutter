package com.farfarfun.funread.ui.association

import android.app.Application
import android.net.Uri
import androidx.lifecycle.MutableLiveData
import androidx.lifecycle.viewModelScope
import com.farfarfun.funread.api.AssociatedFile
import com.farfarfun.funread.api.associatedFile
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.AppPattern.FileKind
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.exception.InvalidBooksDirException
import com.farfarfun.funread.help.config.AppConfig
import java.io.File
import java.util.UUID
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class FileAssociationViewModel(application: Application) : BaseAssociationViewModel(application) {
    val openBook = MutableLiveData<Book>()
    val confirm = MutableLiveData<String?>()
    val chooseFolder = MutableLiveData<Boolean>()
    private val temp = File(application.cacheDir, "share-${UUID.randomUUID()}")
    private lateinit var selection: AssociatedFile
    var started = false
        private set

    fun dispatchIntent(uri: Uri) {
        if (started) return
        started = true
        request {
            selection = withContext(IO) { associatedFile(uri, temp) }
            val kind = selection.rules
            when {
                kind != null -> successLive.value = kind to selection.file.uri.toString()
                selection.kind == FileKind.UNKNOWN -> confirm.value = selection.original.name
                else -> accept()
            }
        }
    }

    fun accept() {
        confirm.value = null
        val storage = AppConfig.defaultBookTreeUri?.takeIf { it.isNotBlank() }
        if (selection.needsFolder && storage == null) chooseFolder.value = true else open(storage)
    }

    fun open(storage: String?) {
        if (!::selection.isInitialized) return
        request { openBook.value = withContext(IO) { selection.open(storage) } }
    }

    private fun request(action: suspend () -> Unit) {
        viewModelScope.launch {
            try {
                action()
            } catch (_: InvalidBooksDirException) {
                chooseFolder.value = true
            } catch (error: Exception) {
                ensureActive()
                val message = "无法打开文件\n${error.localizedMessage}"
                AppLog.put(message, error)
                errorLive.value = message
            }
        }
    }

    override fun onCleared() {
        temp.deleteRecursively()
        super.onCleared()
    }
}
