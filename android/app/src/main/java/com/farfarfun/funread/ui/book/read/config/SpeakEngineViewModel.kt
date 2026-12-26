package com.farfarfun.funread.ui.book.read.config

import android.app.Application
import android.speech.tts.TextToSpeech
import com.farfarfun.funread.api.SpeechChoice
import com.farfarfun.funread.api.SpeechEngines
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.data.entities.HttpTTS
import com.farfarfun.funread.lib.dialogs.SelectItem
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.Dispatchers.IO

class SpeakEngineViewModel(application: Application) : BaseViewModel(application) {
    private val choice = SpeechChoice()
    private val writes = IO.limitedParallelism(1)
    private var saving = false
    private var items = emptyList<HttpTTS>()
    var selected = choice.initial

    val systems: List<SelectItem<String>> by lazy {
        val tts = TextToSpeech(context, null)
        try {
            listOf(SelectItem("系统默认", "")) +
                tts.engines.distinctBy { it.name }.map { SelectItem(it.label, it.name) }
        } finally {
            tts.shutdown()
        }
    }

    val selectedSystem: String?
        get() = if (selected?.toLongOrNull() == null) SpeechEngines.system(selected)?.value.orEmpty() else null

    fun update(items: List<HttpTTS>) {
        this.items = items
        val id = selected?.toLongOrNull() ?: return
        if (items.none { it.id == id }) selected = null
    }

    fun save(bookOnly: Boolean, done: () -> Unit) {
        if (saving) return
        val key = selected
        val id = key?.toLongOrNull()
        val expected = items.firstOrNull { it.id == id }
        saving = true
        executeLazy(context = writes) { choice.save(key, expected, bookOnly) }
            .onSuccess { done() }.onError { context.toastOnUi(it.localizedMessage) }
            .onFinally { saving = false }.start()
    }

    fun delete(engine: HttpTTS) {
        executeLazy(context = writes) { SpeechEngines.delete(engine) }
            .onError { context.toastOnUi(it.localizedMessage) }.start()
    }

    fun export(ready: (ByteArray) -> Unit) {
        executeLazy(context = writes) { SpeechEngines.export() }.onSuccess { ready(it) }
            .onError { context.toastOnUi(it.localizedMessage) }.start()
    }

    fun importDefault() {
        executeLazy(context = writes) { SpeechEngines.restoreDefaults() }
            .onError { context.toastOnUi(it.localizedMessage) }.start()
    }
}
