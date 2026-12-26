package com.farfarfun.funread.ui.association

import android.app.Application
import android.net.Uri
import androidx.lifecycle.MutableLiveData
import androidx.lifecycle.viewModelScope
import com.farfarfun.funread.R
import com.farfarfun.funread.api.detectRules
import com.farfarfun.funread.api.downloadImport
import com.farfarfun.funread.api.installLayout
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

class OnLineImportViewModel(app: Application) : BaseAssociationViewModel(app) {
    val installed = MutableLiveData<Boolean>()
    var requested = false
        private set
    private var preview: File? = null

    fun download(url: String, layout: Boolean) {
        if (requested) return
        requested = true
        viewModelScope.launch {
            var pending: File? = null
            try {
                val (config, kind) = withContext(IO) {
                    val file = File.createTempFile("scheme-", ".json", context.cacheDir)
                    pending = file
                    val config = downloadImport(url, layout, file)
                    config to if (config == null) file.inputStream().use(::detectRules) else ""
                }
                if (config != null) {
                    installLayout(config)
                    installed.value = true
                } else {
                    check(kind.isNotEmpty()) { "格式不对" }
                    val file = checkNotNull(pending)
                    preview = file
                    successLive.value = kind to Uri.fromFile(file).toString()
                }
            } catch (error: Exception) {
                ensureActive()
                errorLive.value = error.localizedMessage ?: context.getString(R.string.unknown_error)
            } finally {
                if (pending !== preview) pending?.delete()
            }
        }
    }

    override fun onCleared() {
        preview?.delete()
        super.onCleared()
    }
}
