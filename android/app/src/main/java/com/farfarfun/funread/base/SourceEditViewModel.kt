package com.farfarfun.funread.base

import android.app.Application
import android.content.Intent
import androidx.lifecycle.viewModelScope
import com.farfarfun.funread.api.SourceRequests
import com.farfarfun.funread.data.entities.BaseSource
import com.farfarfun.funread.help.http.CookieStore
import com.farfarfun.funread.utils.getClipText
import com.farfarfun.funread.utils.printOnDebug
import com.farfarfun.funread.utils.toastOnUi

abstract class SourceEditViewModel<T : BaseSource>(
    application: Application,
    private val load: (String) -> T?,
    private val write: suspend (T?, T) -> T,
    private val parse: suspend (String) -> T
) : BaseViewModel(application) {
    var autoComplete = false
    var source: T? = null
        private set
    // A pasted new source may include fields that have no editor row. It is not a saved row.
    private var imported: T? = null
    internal val draftSource: T? get() = source ?: imported
    private val imports = SourceRequests()

    fun initData(intent: Intent, display: () -> Unit) {
        val key = intent.getStringExtra("sourceUrl")
        executeLazy {
            key?.let(load)
        }.onSuccess {
            source = it
        }.onError {
            context.toastOnUi(it.localizedMessage)
        }.onFinally {
            display()
        }.start()
    }

    fun save(draft: T, success: (T) -> Unit) {
        imports.cancel()
        val original = source
        executeLazy {
            write(original, draft)
        }.onSuccess {
            source = it
            imported = null
            success(it)
        }.onError {
            context.toastOnUi(it.localizedMessage)
            it.printOnDebug()
        }.start()
    }

    fun pasteSource(display: (T) -> Unit) {
        val text = runCatching { context.getClipText() }.getOrElse {
            context.toastOnUi(it.localizedMessage)
            return
        }
        if (text.isNullOrBlank()) context.toastOnUi("剪贴板为空")
        else importSource(text, display)
    }

    fun importSource(text: String, display: (T) -> Unit) {
        imports.start(viewModelScope, { parse(text) }) { result ->
            result.onSuccess {
                if (source == null) imported = it
                display(it)
            }.onFailure { context.toastOnUi(it.localizedMessage) }
        }
    }

    fun cancelImport() = imports.cancel()

    fun clearCookie(url: String) {
        execute { CookieStore.removeCookie(url) }
    }
}
