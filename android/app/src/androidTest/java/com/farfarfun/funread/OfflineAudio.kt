package com.farfarfun.funread

import android.content.Intent
import android.os.SystemClock
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.constant.Status
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.model.AudioPlay
import com.farfarfun.funread.service.AudioPlayService
import com.farfarfun.funread.ui.book.audio.AudioPlayActivity
import fi.iki.elonen.NanoHTTPD
import java.io.ByteArrayInputStream
import org.junit.Assert.assertEquals

internal fun playOfflineAudio(intent: Intent, bookUrl: String) {
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val wav = instrumentation.context.assets.open("ci.wav").use { it.readBytes() }
    val server = object : NanoHTTPD("127.0.0.1", 0) {
        override fun serve(session: IHTTPSession): Response {
            val range = session.headers["range"]?.removePrefix("bytes=")
            val start = range?.substringBefore('-')?.toIntOrNull() ?: 0
            val end = range?.substringAfter('-')?.toIntOrNull()?.coerceAtMost(wav.lastIndex) ?: wav.lastIndex
            if (start !in 0..end) return newFixedLengthResponse(Response.Status.RANGE_NOT_SATISFIABLE, "text/plain", "")
            val length = end - start + 1
            val status = if (range == null) Response.Status.OK else Response.Status.PARTIAL_CONTENT
            return newFixedLengthResponse(status, "audio/wav", ByteArrayInputStream(wav, start, length), length.toLong()).apply {
                addHeader("Accept-Ranges", "bytes")
                if (range != null) addHeader("Content-Range", "bytes $start-$end/${wav.size}")
            }
        }
    }
    fun await(label: String, done: () -> Boolean) {
        val deadline = SystemClock.elapsedRealtime() + 15000
        while (SystemClock.elapsedRealtime() < deadline) {
            instrumentation.waitForIdleSync()
            if (done()) return
            SystemClock.sleep(100)
        }
        error("$label status=${AudioPlay.status} at ${AudioPlay.durChapterPos}/${AudioPlay.durAudioSize}")
    }
    server.start()
    try {
        ActivityScenario.launch<AudioPlayActivity>(intent).use { scenario ->
            expectVisible("Chapter A", "01:23")
            scenario.onActivity {
                AudioPlay.durPlayUrl = "http://127.0.0.1:${server.listeningPort}/ci.wav"
                AudioPlay.play()
            }
            await("play") {
                AudioPlay.status == Status.PLAY && AudioPlay.durAudioSize == 120000 &&
                    AudioPlay.durChapterPos in 84000..119999
            }
            scenario.onActivity { AudioPlay.pause(it) }
            await("pause") { AudioPlay.status == Status.PAUSE && AudioPlayService.pause }
            scenario.onActivity { AudioPlay.adjustProgress(12345) }
            await("seek") { appDb.bookDao.getBook(bookUrl)?.durChapterPos == 12345 }
            scenario.onActivity { AudioPlay.resume(it) }
            await("resume") { AudioPlay.status == Status.PLAY && AudioPlay.durChapterPos in 12346..60000 }
            scenario.onActivity { AudioPlay.stop() }
            await("stop") { !AudioPlayService.isRun && AudioPlay.status == Status.STOP }
            assertEquals(120000L, appDb.bookChapterDao.getChapter(bookUrl, 0)?.end)
            await("save") { appDb.bookDao.getBook(bookUrl)?.durChapterPos == AudioPlay.durChapterPos }
        }
    } finally {
        AudioPlay.stop()
        server.stop()
    }
}
