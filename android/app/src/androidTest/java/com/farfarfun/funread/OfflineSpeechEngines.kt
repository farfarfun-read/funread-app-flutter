package com.farfarfun.funread

import android.annotation.SuppressLint
import android.net.Uri
import androidx.media3.datasource.DataSpec
import com.farfarfun.funread.api.SpeechAudio
import com.farfarfun.funread.api.SpeechDownloads
import com.farfarfun.funread.help.exoplayer.InputStreamDataSource
import java.io.ByteArrayInputStream
import java.io.EOFException
import java.io.File
import kotlinx.coroutines.runBlocking
import com.farfarfun.funread.api.SpeechChoice
import com.farfarfun.funread.api.SpeechEngines
import com.farfarfun.funread.api.SpeechRate
import com.farfarfun.funread.api.saveReaderOptions
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.HttpTTS
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.globalExecutor
import com.farfarfun.funread.lib.dialogs.SelectItem
import com.farfarfun.funread.model.ReadAloud
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.defaultSharedPreferences
import splitties.init.appCtx
import java.util.concurrent.TimeUnit

@SuppressLint("UnsafeOptInUsageError")
private fun checkSpeechDownloads(audio: SpeechAudio) {
    val bytes = byteArrayOf(4, 5, 6)
    var closed = 0
    val source = InputStreamDataSource {
        object : ByteArrayInputStream(bytes) {
            override fun skip(n: Long) = 0L
            override fun close() { closed++ }
        }
    }
    val spec = DataSpec.Builder().setUri(Uri.parse("file:///voice.mp3"))
    for (offset in 0..2) {
        val output = ByteArray(bytes.size)
        source.open(spec.setPosition(offset.toLong()).build())
        try {
            val count = source.read(output, 0, output.size)
            check(output.copyOf(count).contentEquals(bytes.drop(offset).toByteArray()))
        } finally {
            source.close()
        }
    }
    check(runCatching { source.open(spec.setPosition(4).build()) }.exceptionOrNull() is EOFException)
    source.close()
    check(closed == 4)
    val folder = File(appCtx.cacheDir, "ci-speech-${System.nanoTime()}")
    check(folder.mkdir())
    try {
        val downloads = SpeechDownloads(audio, folder) { bytes.inputStream() }
        runBlocking {
            val silent = downloads.file("。", "甲")
            check(silent.readBytes().contentEquals(bytes))
            val cache = File(folder, downloads.key("你好", "甲") + ".mp3")
            cache.writeBytes(bytes)
            check(downloads.file("你好", "甲") == cache)
            check(silent.setLastModified(1000) && cache.setLastModified(1000))
            SpeechDownloads.trim(folder, "甲")
            check(!silent.exists() && cache.isFile)
            SpeechDownloads.trim(folder, "乙")
            check(!cache.exists())
        }
    } finally {
        folder.deleteRecursively()
    }
}

internal fun checkSpeechEngines() {
    val engines = appDb.httpTTSDao
    val books = appDb.bookDao
    val key = "https://offline.invalid/voice-book"
    val book = Book(bookUrl = key, origin = key, name = "CI voice book")
    val first = HttpTTS(id = -4611686018427387132L, name = "CI voice", url = "/audio",
        header = "X-Test: private", enabledCookieJar = true, jsLib = "var x=1", concurrentRate = null)
    val other = first.copy(id = 4611686018427387132L)
    val system = GSON.toJson(SelectItem("系统默认", ""))
    val prefs = appCtx.defaultSharedPreferences
    val initial = prefs.all
    fun stored() = checkNotNull(books.getBook(key))
    check(!books.has(key) && books.getBook(book.name, book.author) == null)
    check(engines.get(first.id) == null && engines.get(other.id) == null)
    try {
        val created = SpeechEngines.save(null, first)
        val second = SpeechEngines.save(null, other)
        val selected = first.id.toString()
        check(SpeechEngines.http(selected) == created && SpeechEngines.http(other.id.toString()) == second)
        check(SpeechEngines.http("9".repeat(50)) == null)
        check(SpeechEngines.summary(selected, listOf(created), "系统") == first.name)
        check(SpeechEngines.summary(system, emptyList(), "系统") == "系统默认")
        check(SpeechEngines.summary("invalid", emptyList(), "系统") == "系统")
        val fields = other.copy(name = "新声音", jsLib = null, enabledCookieJar = false, concurrentRate = "")
        val saved = SpeechEngines.save(created, fields)
        check(saved == created.copy(name = fields.name, lastUpdateTime = saved.lastUpdateTime))
        check(saved.lastUpdateTime > created.lastUpdateTime && SpeechEngines.open(other.id) == second)
        check(runCatching { SpeechEngines.save(created, created) }.isFailure)
        check(runCatching { SpeechEngines.save(null, saved) }.isFailure)
        check(runCatching { SpeechEngines.delete(created) }.isFailure)
        check(SpeechEngines.open(first.id) == saved)
        fun audio(engine: HttpTTS, speed: Int = 10) = SpeechAudio(engine, speed).cacheName("中文😀", "第一章")
        checkSpeechDownloads(SpeechAudio(saved, 10))
        val filename = audio(saved)
        check(filename.matches(Regex("[a-fA-F0-9]{16}_[a-fA-F0-9]{16}")))
        check(filename != audio(created) && filename != audio(saved, 20) && filename != audio(saved.copy(id = other.id)))
        check(filename != audio(saved.copy(url = "/other")))
        check(filename == audio(saved.copy(header = null)))

        AppConfig.ttsFlowSys = false
        SpeechRate.change(Int.MAX_VALUE)
        check(SpeechRate.manual == 45 && SpeechRate.playback == 50)
        AppConfig.ttsFlowSys = true
        check(!SpeechRate.change(0) && SpeechRate.playback == 10 && SpeechRate.manual == 45)
        AppConfig.ttsFlowSys = false
        check(SpeechRate.change(-5) && SpeechRate.manual == 0 && SpeechRate.playback == 5)

        AppConfig.ttsEngine = system
        var active = book
        fun picker() = SpeechChoice { active }
        val stale = picker()
        active = book.copy()
        check(runCatching { stale.save(selected, saved, true) }.isFailure)
        active = book
        check(runCatching { picker().save(selected, created, true) }.isFailure)
        picker().save(selected, saved, true)
        check(!books.has(key) && book.getTtsEngine() == selected && AppConfig.ttsEngine == system)
        books.insert(book)
        val delayed = stored()
        val oldChoice = picker()
        val choice = picker()
        books.update(stored().apply { setReverseToc(true) })
        choice.save(other.id.toString(), second, true)
        delayed.setPageAnim(1)
        delayed.saveReaderOptions()
        globalExecutor.submit {}.get(10, TimeUnit.SECONDS)
        check(stored().let { it.getReverseToc() && it.config.pageAnim == 1 && it.getTtsEngine() == other.id.toString() })
        check(runCatching { oldChoice.save(system, null, true) }.isFailure)
        val staleGeneral = picker()
        AppConfig.ttsEngine = other.id.toString()
        check(runCatching { staleGeneral.save(selected, saved, false) }.isFailure)
        check(stored().getTtsEngine() == other.id.toString())
        picker().save(selected, saved, false)
        check(AppConfig.ttsEngine == selected && stored().getTtsEngine() == null && book.getTtsEngine() == null)
        if (ReadAloud.ttsEngine == selected) check(ReadAloud.httpTTS == saved)
        picker().save(system, null, false)
        check(AppConfig.ttsEngine == system && picker().initial == system)
        if (ReadAloud.ttsEngine == system) check(ReadAloud.httpTTS == null)
        SpeechEngines.delete(saved)
        check(runCatching { SpeechEngines.save(saved, fields) }.isFailure)
        check(engines.get(first.id) == null)
    } finally {
        val editor = prefs.edit()
        for (keyName in listOf(PreferKey.ttsEngine, PreferKey.ttsFollowSys, PreferKey.ttsSpeechRate)) {
            when (val old = initial[keyName]) {
                is Int -> editor.putInt(keyName, old)
                is Boolean -> editor.putBoolean(keyName, old)
                is String -> editor.putString(keyName, old)
                else -> editor.remove(keyName)
            }
        }
        editor.apply()
        books.delete(book)
        engines.delete(first, other)
        ReadAloud.upReadAloudClass()
    }
}
