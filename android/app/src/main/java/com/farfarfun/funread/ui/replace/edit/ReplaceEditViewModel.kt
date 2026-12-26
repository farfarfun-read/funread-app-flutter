package com.farfarfun.funread.ui.replace.edit

import android.app.Application
import android.content.Intent
import androidx.lifecycle.viewModelScope
import com.farfarfun.funread.api.SourceRequests
import com.farfarfun.funread.api.replacementRule
import com.farfarfun.funread.api.saveReplacementRule
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonObject
import com.farfarfun.funread.utils.getClipText
import com.farfarfun.funread.utils.toastOnUi

class ReplaceEditViewModel(application: Application) : BaseViewModel(application) {
    private val requests = SourceRequests()
    private var editing = false
    private var saving = false
    var session = 0L
        private set
    var replaceRule: ReplaceRule? = null
        private set

    fun initData(intent: Intent, display: (ReplaceRule) -> Unit) {
        session++
        replaceRule = null
        saving = false
        editing = intent.hasExtra("id")
        val id = if (editing) intent.getLongExtra("id", 0L) else null
        val pattern = intent.getStringExtra("pattern").orEmpty()
        requests.start(viewModelScope, {
            if (id != null) replacementRule(id) else ReplaceRule(
                name = pattern, pattern = pattern, isRegex = intent.getBooleanExtra("isRegex", false),
                scope = intent.getStringExtra("scope")
            )
        }) { result ->
            result.onSuccess {
                replaceRule = it
                display(it)
            }.onFailure { context.toastOnUi(it.localizedMessage) }
        }
    }

    fun pasteRule(display: (ReplaceRule) -> Unit) {
        if (replaceRule == null || saving) return
        val text = runCatching { context.getClipText() }.getOrElse {
            context.toastOnUi(it.localizedMessage)
            return
        }
        if (text.isNullOrBlank()) {
            context.toastOnUi("剪贴板为空")
            return
        }
        requests.start(viewModelScope, {
            checkNotNull(GSON.fromJsonObject<ReplaceRule>(text).getOrNull()) { "格式不对" }
        }) { result ->
            result.onSuccess(display).onFailure { context.toastOnUi(it.localizedMessage) }
        }
    }

    fun save(draft: ReplaceRule, success: () -> Unit) {
        val base = replaceRule ?: return
        if (saving || draft.id != base.id) return
        requests.cancel()
        saving = true
        val original = base.takeIf { editing }
        executeLazy { saveReplacementRule(original, draft) }.onSuccess {
            if (replaceRule === base) success()
        }.onError {
            if (replaceRule === base) {
                saving = false
                context.toastOnUi("保存失败，${it.localizedMessage}")
            }
        }.start()
    }
}
