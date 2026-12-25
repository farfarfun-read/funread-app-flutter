package com.farfarfun.funread.ui.book.source.edit

import android.app.Application
import android.content.Intent
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.api.editedBookSource
import com.farfarfun.funread.api.saveBookSourceEdit
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.help.RuleComplete
import com.farfarfun.funread.help.http.CookieStore
import com.farfarfun.funread.help.http.newCallStrResponse
import com.farfarfun.funread.help.http.okHttpClient
import com.farfarfun.funread.help.storage.ImportOldData
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonArray
import com.farfarfun.funread.utils.fromJsonObject
import com.farfarfun.funread.utils.getClipText
import com.farfarfun.funread.utils.isAbsUrl
import com.farfarfun.funread.utils.isJsonArray
import com.farfarfun.funread.utils.isJsonObject
import com.farfarfun.funread.utils.jsonPath
import com.farfarfun.funread.utils.printOnDebug
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.Dispatchers


class BookSourceEditViewModel(application: Application) : BaseViewModel(application) {
    var autoComplete = false
    var bookSource: BookSource? = null

    fun initData(intent: Intent, onFinally: () -> Unit) {
        val key = intent.getStringExtra("sourceUrl")
        executeLazy {
            key?.let(::editedBookSource)
        }.onSuccess {
            bookSource = it
        }.onError {
            context.toastOnUi(it.localizedMessage)
        }.onFinally {
            onFinally()
        }.start()
    }

    fun save(source: BookSource, success: ((BookSource) -> Unit)? = null) {
        val original = bookSource
        executeLazy {
            saveBookSourceEdit(original, source)
        }.onSuccess {
            bookSource = it
            success?.invoke(it)
        }.onError {
            context.toastOnUi(it.localizedMessage)
            it.printOnDebug()
        }.start()
    }

    fun pasteSource(onSuccess: (source: BookSource) -> Unit) {
        execute(context = Dispatchers.Main) {
            val text = context.getClipText()
            if (text.isNullOrBlank()) {
                throw NoStackTraceException("剪贴板为空")
            } else {
                importSource(text, onSuccess)
            }
        }.onError {
            context.toastOnUi(it.localizedMessage ?: "Error")
            it.printOnDebug()
        }
    }

    fun importSource(text: String, finally: (source: BookSource) -> Unit) {
        execute {
            importSource(text)
        }.onSuccess {
            finally.invoke(it)
        }.onError {
            context.toastOnUi(it.localizedMessage ?: "Error")
            it.printOnDebug()
        }
    }

    suspend fun importSource(text: String): BookSource {
        return when {
            text.isAbsUrl() -> {
                val text1 = okHttpClient.newCallStrResponse { url(text) }.body
                importSource(text1!!)
            }

            text.isJsonArray() -> {
                if (text.contains("ruleSearchUrl") || text.contains("ruleFindUrl")) {
                    val items: List<Map<String, Any>> = jsonPath.parse(text).read("$")
                    val jsonItem = jsonPath.parse(items[0])
                    ImportOldData.fromOldBookSource(jsonItem)
                } else {
                    GSON.fromJsonArray<BookSource>(text).getOrThrow()[0]
                }
            }

            text.isJsonObject() -> {
                if (text.contains("ruleSearchUrl") || text.contains("ruleFindUrl")) {
                    val jsonItem = jsonPath.parse(text)
                    ImportOldData.fromOldBookSource(jsonItem)
                } else {
                    GSON.fromJsonObject<BookSource>(text).getOrThrow()
                }
            }

            else -> throw NoStackTraceException("格式不对")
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