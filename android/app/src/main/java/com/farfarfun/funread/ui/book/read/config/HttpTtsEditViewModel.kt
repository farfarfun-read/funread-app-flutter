package com.farfarfun.funread.ui.book.read.config

import android.app.Application
import android.os.Bundle
import androidx.lifecycle.viewModelScope
import com.farfarfun.funread.api.SourceRequests
import com.farfarfun.funread.api.SpeechEngines
import com.farfarfun.funread.api.importTtsDraft
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.data.entities.HttpTTS
import com.farfarfun.funread.utils.getClipText
import com.farfarfun.funread.utils.toastOnUi

class HttpTtsEditViewModel(app: Application) : BaseViewModel(app) {
    private val requests = SourceRequests()
    internal var original: HttpTTS? = null
        private set
    private val newId = System.currentTimeMillis()
    var ready = false
        private set
    private var saving = false
    val id get() = original?.id ?: newId

    fun initData(arguments: Bundle?, display: (HttpTTS) -> Unit) {
        if (ready) return // The restored form already holds any unsaved edits.
        if (arguments?.containsKey("id") != true) {
            ready = true
            return
        }
        val key = arguments.getLong("id")
        requests.start(viewModelScope, { SpeechEngines.open(key) }) { result ->
            result.onSuccess {
                original = it
                ready = true
                display(it)
            }.onFailure { context.toastOnUi(it.localizedMessage) }
        }
    }

    fun draft(fields: HttpTTS) = SpeechEngines.draft(original, fields)

    fun save(fields: HttpTTS, success: () -> Unit) {
        if (!ready || saving || id != fields.id) return
        requests.cancel()
        saving = true
        val base = original
        executeLazy { SpeechEngines.save(base, fields) }.onSuccess {
            original = it
            success()
        }.onError {
            context.toastOnUi(it.localizedMessage)
        }.onFinally { saving = false }.start()
    }

    fun importFromClip(display: (HttpTTS) -> Unit) {
        val text = runCatching { context.getClipText() }.getOrElse {
            context.toastOnUi(it.localizedMessage)
            return
        }
        if (text.isNullOrBlank()) context.toastOnUi("剪贴板为空")
        else importSource(text, display)
    }

    fun cancelLoad() = requests.cancel()

    private fun importSource(text: String, display: (HttpTTS) -> Unit) {
        if (!ready || saving) return
        requests.start(viewModelScope, { importTtsDraft(text) }) { result ->
            result.onSuccess(display).onFailure { context.toastOnUi(it.localizedMessage) }
        }
    }
}
