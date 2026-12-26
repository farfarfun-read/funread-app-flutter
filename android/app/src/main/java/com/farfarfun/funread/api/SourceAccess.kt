package com.farfarfun.funread.api

import com.farfarfun.funread.data.entities.BaseSource
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.HttpTTS
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.utils.GSON
import com.script.rhino.runScriptWithContext
import kotlin.coroutines.coroutineContext
import kotlinx.coroutines.ensureActive

internal fun BaseSource.requireCurrentSource() {
    val current = when (this) {
        is BookSource -> editedBookSource(bookSourceUrl)?.let {
            it.lastUpdateTime == lastUpdateTime && it.matchesEditor(this)
        }
        is RssSource -> editedRssSource(sourceUrl)?.let {
            it.lastUpdateTime == lastUpdateTime && it.matchesEditor(this)
        }
        is HttpTTS -> SpeechEngines.http(id.toString()) == this
        else -> false
    }
    check(current == true) { "来源已变更，请重新打开" }
}

internal suspend fun loginSource(type: String?, key: String?): Pair<BaseSource, Map<String, String>> {
    require(!key.isNullOrBlank()) { "没有参数" }
    val source = checkNotNull(when (type) {
        "bookSource" -> editedBookSource(key)
        "rssSource" -> editedRssSource(key)
        "httpTts" -> SpeechEngines.http(key)
        else -> null
    }) { "未找到书源" }
    val headers = runScriptWithContext { source.getHeaderMap(true) }
    coroutineContext.ensureActive()
    source.requireCurrentSource()
    return source to headers
}

internal suspend fun BaseSource.loginAction(action: String, values: HashMap<String, String>) {
    requireCurrentSource()
    val script = getLoginJs() ?: return
    runScriptWithContext {
        evalJS("$script\n$action") { put("result", values) }
    }
}

internal suspend fun BaseSource.submitLogin(values: Map<String, String>) {
    coroutineContext.ensureActive()
    requireCurrentSource()
    if (values.isEmpty()) {
        removeLoginInfo()
        return
    }
    check(putLoginInfo(GSON.toJson(values))) { "无法保存登录信息" }
    runScriptWithContext { login() }
}
