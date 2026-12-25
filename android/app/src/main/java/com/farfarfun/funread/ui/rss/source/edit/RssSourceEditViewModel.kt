package com.farfarfun.funread.ui.rss.source.edit

import android.app.Application
import android.content.Intent
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.api.editedRssSource
import com.farfarfun.funread.api.saveRssSourceEdit
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.help.RuleComplete
import com.farfarfun.funread.help.http.CookieStore
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonObject
import com.farfarfun.funread.utils.getClipText
import com.farfarfun.funread.utils.printOnDebug
import com.farfarfun.funread.utils.stackTraceStr
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.Dispatchers


class RssSourceEditViewModel(application: Application) : BaseViewModel(application) {
    var autoComplete = false
    var rssSource: RssSource? = null

    fun initData(intent: Intent, onFinally: () -> Unit) {
        val key = intent.getStringExtra("sourceUrl")
        executeLazy {
            key?.let(::editedRssSource)
        }.onSuccess {
            rssSource = it
        }.onError {
            context.toastOnUi(it.localizedMessage)
        }.onFinally {
            onFinally()
        }.start()
    }

    fun save(source: RssSource, success: ((RssSource) -> Unit)) {
        val original = rssSource
        executeLazy {
            saveRssSourceEdit(original, source)
        }.onSuccess {
            rssSource = it
            success(it)
        }.onError {
            context.toastOnUi(it.localizedMessage)
            it.printOnDebug()
        }.start()
    }

    fun pasteSource(onSuccess: (source: RssSource) -> Unit) {
        execute(context = Dispatchers.Main) {
            var source: RssSource? = null
            context.getClipText()?.let { json ->
                source = GSON.fromJsonObject<RssSource>(json).getOrThrow()
            }
            source
        }.onError {
            context.toastOnUi(it.localizedMessage)
        }.onSuccess {
            if (it != null) {
                onSuccess(it)
            } else {
                context.toastOnUi("格式不对")
            }
        }
    }

    fun importSource(text: String, finally: (source: RssSource) -> Unit) {
        execute {
            val text1 = text.trim()
            GSON.fromJsonObject<RssSource>(text1).getOrThrow().let {
                finally.invoke(it)
            }
        }.onError {
            context.toastOnUi(it.stackTraceStr)
        }
    }

    fun clearCookie(url: String) {
        execute {
            CookieStore.removeCookie(url)
        }
    }

    fun ruleComplete(rule: String?, preRule: String? = null, type: Int = 1): String? {
        if (autoComplete) {
            return RuleComplete.autoComplete(rule, preRule, type)
        }
        return rule
    }

}