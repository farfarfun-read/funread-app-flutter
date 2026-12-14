package com.farfarfun.funread.ui.association

import android.os.Bundle
import androidx.fragment.app.viewModels
import com.farfarfun.funread.R
import com.farfarfun.funread.data.entities.HttpTTS
import com.farfarfun.funread.ui.widget.dialog.CodeDialog
import com.farfarfun.funread.utils.GSON

class ImportHttpTtsDialog() : ImportDialog<HttpTTS, HttpTTS>(R.string.import_tts), CodeDialog.Callback {

    constructor(source: String, finishOnDismiss: Boolean = false) : this() {
        arguments = Bundle().apply {
            putString("source", source)
            putBoolean("finishOnDismiss", finishOnDismiss)
        }
    }

    override val viewModel by viewModels<ImportHttpTtsViewModel>()
    override fun name(item: HttpTTS) = item.name
    override fun updated(item: HttpTTS, local: HttpTTS) = item.lastUpdateTime > local.lastUpdateTime

    override fun onCodeSave(code: String, requestId: String?) {
        requestId?.toInt()?.let {
            HttpTTS.fromJson(code).getOrNull()?.let { source ->
                viewModel.allSources[it] = source
                refresh(it)
            }
        }
    }
}
