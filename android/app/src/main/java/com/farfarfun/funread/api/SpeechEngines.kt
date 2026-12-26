package com.farfarfun.funread.api

import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.HttpTTS
import com.farfarfun.funread.help.DefaultData
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.dialogs.SelectItem
import com.farfarfun.funread.model.ReadAloud
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.MD5Utils
import com.farfarfun.funread.utils.fromJsonObject
import kotlinx.coroutines.flow.catch
import java.util.concurrent.Callable

internal object SpeechEngines {
    private val dao get() = appDb.httpTTSDao

    fun rows() = dao.flowAll().catch {
        AppLog.put("朗读引擎界面获取数据失败\n${it.localizedMessage}", it)
    }

    fun export() = GSON.toJson(dao.all).toByteArray()
    fun http(key: String?): HttpTTS? {
        val id = key?.toLongOrNull() ?: return null
        return dao.get(id)
    }

    fun system(key: String?): SelectItem<String>? {
        if (key == null || !key.trimStart().startsWith('{')) return null
        return GSON.fromJsonObject<SelectItem<String>>(key).getOrNull()
    }

    fun summary(key: String?, rows: List<HttpTTS>, fallback: String): String {
        val id = key?.toLongOrNull()
        return if (id != null) rows.firstOrNull { it.id == id }?.name ?: fallback
        else system(key)?.title ?: fallback
    }

    fun open(id: Long) = checkNotNull(dao.get(id)) { "朗读引擎已删除，请重新打开" }

    // Neither the HTTP form nor a pasted definition owns the existing id, JS library or cookie option.
    fun draft(original: HttpTTS?, fields: HttpTTS): HttpTTS {
        if (original == null) return fields
        fun field(before: String?, value: String?) = if (before.orEmpty() == value.orEmpty()) before else value
        return original.copy(
            name = fields.name, url = fields.url,
            contentType = field(original.contentType, fields.contentType),
            concurrentRate = field(original.concurrentRate, fields.concurrentRate),
            loginUrl = field(original.loginUrl, fields.loginUrl),
            loginUi = field(original.loginUi, fields.loginUi),
            loginCheckJs = field(original.loginCheckJs, fields.loginCheckJs),
            header = field(original.header, fields.header)
        )
    }

    fun save(original: HttpTTS?, fields: HttpTTS): HttpTTS {
        val saved = appDb.runInTransaction(Callable {
            val row = draft(original, fields)
            val current = dao.get(row.id)
            checkWrite(original != null, current != null, original?.id == row.id, current != null)
            check(current == original) { "朗读引擎已变更，请重新打开" }
            val now = System.currentTimeMillis()
            val updated = row.copy(lastUpdateTime = maxOf(now, (current?.lastUpdateTime ?: 0L) + 1))
            if (current == null) dao.insert(updated) else dao.update(updated)
            updated
        })
        if (ReadAloud.ttsEngine?.toLongOrNull() == saved.id) ReadAloud.upReadAloudClass()
        return saved
    }

    fun delete(engine: HttpTTS) {
        appDb.runInTransaction {
            check(dao.get(engine.id) == engine) { "朗读引擎已变更，请重新选择" }
            dao.delete(engine)
        }
        if (ReadAloud.ttsEngine?.toLongOrNull() == engine.id) ReadAloud.upReadAloudClass()
    }

    fun restoreDefaults() {
        appDb.runInTransaction { DefaultData.importDefaultHttpTTS() }
        refreshIfChanged()
    }

    fun refreshIfChanged() {
        val active = ReadAloud.ttsEngine
        if (active?.toLongOrNull() != null && http(active) != ReadAloud.httpTTS) ReadAloud.upReadAloudClass()
    }
}

// A picker can outlive the open book or another picker. Check both before changing its scope.
internal class SpeechChoice(private val activeBook: () -> Book? = { ReadBook.book }) {
    private val active = activeBook()
    private val before = active?.let { it.copy(readConfig = it.readConfig?.copy()) }
    private val general = AppConfig.ttsEngine
    val initial = before?.readConfig?.ttsEngine ?: general

    fun save(selected: String?, expected: HttpTTS?, bookOnly: Boolean) = synchronized(SpeechEngines) {
        check(!bookOnly || active != null) { "未打开书籍" }
        val next = selected.takeIf { bookOnly }
        appDb.runInTransaction {
            check(activeBook() === active && (before == null || active != null &&
                active.sameSourceBook(before) && active.readConfig?.ttsEngine == before.readConfig?.ttsEngine)) {
                "当前书籍已变更，请重新选择"
            }
            if (!bookOnly) check(AppConfig.ttsEngine == general) { "通用朗读引擎已变更，请重新选择" }
            if (selected?.toLongOrNull() != null) {
                check(expected != null && SpeechEngines.http(selected) == expected) { "朗读引擎已变更，请重新选择" }
            }
            if (before != null) {
                val stored = editedBook(before.bookUrl)
                if (stored != null) {
                    check(stored.sameSourceBook(before) && stored.readConfig?.ttsEngine == before.readConfig?.ttsEngine) {
                        "本书朗读引擎已变更，请重新选择"
                    }
                    if (stored.readConfig?.ttsEngine != next) {
                        stored.setTtsEngine(next)
                        appDb.bookDao.update(stored)
                    }
                }
            }
        }
        if (!bookOnly) AppConfig.ttsEngine = selected
        if (active?.readConfig?.ttsEngine != next) active?.setTtsEngine(next)
        ReadAloud.upReadAloudClass()
    }
}

internal object SpeechRate {
    val manual get() = AppConfig.ttsSpeechRate.coerceIn(0, 45)
    val playback get() = AppConfig.speechRatePlay.coerceIn(0, 45) + 5

    fun change(value: Int): Boolean {
        if (AppConfig.ttsFlowSys) return false
        val bounded = value.coerceIn(0, 45)
        if (bounded == AppConfig.ttsSpeechRate) return false
        AppConfig.ttsSpeechRate = bounded
        return true
    }
}

// A stream can open long after its player item was queued. Its URL and speed must match the cache key.
internal class SpeechAudio(val engine: HttpTTS, val speed: Int = SpeechRate.playback) {
    private val prefix = "${engine.id}:${engine.lastUpdateTime}:$speed:${engine.url.length}:${engine.url}"

    fun cacheName(content: String, title: String?) =
        MD5Utils.md5Encode16(title.orEmpty()) + "_" + MD5Utils.md5Encode16("$prefix:$content")
}
