package com.farfarfun.funread

import android.app.Notification
import android.app.NotificationManager
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSession
import android.media.session.PlaybackState
import com.farfarfun.funread.constant.NotificationId
import android.content.Intent
import android.view.KeyEvent
import com.farfarfun.funread.receiver.MediaButtonReceiver
import android.os.SystemClock
import android.os.ParcelFileDescriptor
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.utils.defaultSharedPreferences
import com.farfarfun.funread.utils.putPrefBoolean
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.constant.BookSourceType
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.constant.Status
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.rule.ContentRule
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.model.AudioPlay
import com.farfarfun.funread.service.AudioPlayService
import com.farfarfun.funread.ui.book.audio.AudioPlayActivity
import fi.iki.elonen.NanoHTTPD
import java.io.ByteArrayInputStream
import java.util.concurrent.ConcurrentLinkedQueue
import org.junit.Assert.assertEquals

internal fun audioFixture(capture: (String) -> Unit) {
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val context = instrumentation.targetContext
    if (InstrumentationRegistry.getArguments().getString("phase") == "upgrade") {
        // Reopen the original player's saved position before starting a new loopback server.
        val marker = context.filesDir.resolve("ci-audio-position")
        val (url, millis) = marker.readLines()
        val saved = checkNotNull(appDb.bookDao.getBook(url))
        val position = millis.toInt()
        try {
            assertEquals(position, saved.durChapterPos)
            assertEquals(120000L, appDb.bookChapterDao.getChapter(url, 0)?.end)
            val intent = Intent(context, AudioPlayActivity::class.java).putExtra("bookUrl", url)
            ActivityScenario.launch<AudioPlayActivity>(intent).use {
                val elapsed = "%02d:%02d".format(java.util.Locale.ROOT, position / 60000, position / 1000 % 60)
                expectVisible(saved.name, "Chapter A", elapsed, "02:00")
                it.onActivity { assertEquals(position, AudioPlay.durChapterPos) }
            }
        } finally {
            appDb.bookChapterDao.delByBook(url)
            appDb.bookDao.delete(saved)
            marker.delete()
        }
    }
    val wav = instrumentation.context.assets.open("ci.wav").use { it.readBytes() }
    val requests = ConcurrentLinkedQueue<String>()
    val server = object : NanoHTTPD("127.0.0.1", 0) {
        override fun serve(session: IHTTPSession): Response {
            requests.add(session.uri)
            when (session.uri) {
                "/chapter" -> return newFixedLengthResponse(Response.Status.OK, "text/html",
                    """<audio src="http://127.0.0.1:$listeningPort/ci.wav"></audio>""")
                "/ci.wav" -> Unit
                else -> return newFixedLengthResponse(Response.Status.NOT_FOUND, "text/plain", "")
            }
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
    server.start()
    try {
        playAudio("http://127.0.0.1:${server.listeningPort}", requests, capture)
    } finally {
        server.stop()
    }
}

private fun playAudio(origin: String, requests: Collection<String>, capture: (String) -> Unit) {
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    fun await(label: String, done: () -> Boolean) {
        val deadline = SystemClock.elapsedRealtime() + 15000
        while (SystemClock.elapsedRealtime() < deadline) {
            instrumentation.waitForIdleSync()
            if (done()) return
            SystemClock.sleep(100)
        }
        error("$label requests=$requests url=${AudioPlay.durPlayUrl} status=${AudioPlay.status} at ${AudioPlay.durChapterPos}/${AudioPlay.durAudioSize}")
    }
    val context = instrumentation.targetContext
    val checkLocks = InstrumentationRegistry.getArguments().getString("fixture") == "clean"
    val key = PreferKey.audioPlayWakeLock
    val prefs = context.defaultSharedPreferences
    val original = prefs.all[key] as? Boolean
    fun expectLock(held: Boolean) {
        if (!checkLocks) return
        await("audio wake lock held=$held") {
            val dump = instrumentation.uiAutomation.executeShellCommand("dumpsys power")
            ParcelFileDescriptor.AutoCloseInputStream(dump).bufferedReader().use { reader ->
                reader.readLines().any { "PARTIAL_WAKE_LOCK" in it && "funread:AudioPlayService" in it } == held
            }
        }
    }
    val source = BookSource(bookSourceUrl = origin, bookSourceName = "Offline audio",
        bookSourceType = BookSourceType.audio, ruleContent = ContentRule(content = "@CSS:audio@src"))
    val url = "$origin/book"
    val book = Book(bookUrl = url, type = BookType.audio, name = "CI Audio", author = "Tester",
        origin = origin, tocUrl = "$url/toc", durChapterTitle = "Chapter A",
        totalChapterNum = 1, durChapterPos = 83987)
    val chapter = BookChapter(bookUrl = url, url = "$origin/chapter", title = "Chapter A", end = 3661987L)
    check(appDb.bookDao.getBook(url) == null)
    check(appDb.bookSourceDao.getBookSource(origin) == null)
    var retain = false
    try {
        appDb.bookSourceDao.insert(source)
        appDb.bookDao.insert(book)
        appDb.bookChapterDao.insert(chapter)
        val intent = Intent(context, AudioPlayActivity::class.java).putExtra("bookUrl", url)
        ActivityScenario.launch<AudioPlayActivity>(intent).use {
            expectVisible(book.name, chapter.title, "01:23", "1:01:01")
            capture("audio")
            repeat(4) { clickLabel(context.getString(R.string.play_mode)) }
            clickLabel(context.getString(R.string.set_timer))
            expectVisible(context.getString(R.string.timer_m, 0))
            capture("audioTimer")
        }
        assertEquals(83987, appDb.bookDao.getBook(url)?.durChapterPos)
        ActivityScenario.launch<AudioPlayActivity>(intent).use { scenario ->
            expectVisible("Chapter A", "01:23")
            assertEquals("", AudioPlay.durPlayUrl)
            clickLabel(context.getString(R.string.audio_play))
            await("play") {
                AudioPlay.status == Status.PLAY && AudioPlay.durAudioSize == 120000 &&
                    AudioPlay.durChapterPos in 84000..119999
            }
            assertEquals(listOf("/chapter", "/ci.wav"), requests.distinct())
            assertEquals("$origin/ci.wav", AudioPlay.durPlayUrl)
            assertEquals(AudioPlay.durPlayUrl, BookHelp.getContent(book, chapter))
            if (checkLocks) {
                for (enabled in listOf(true, false, true)) {
                    scenario.onActivity { it.putPrefBoolean(key, enabled) }
                    expectLock(enabled)
                }
            }
            scenario.onActivity { AudioPlay.pause(it) }
            await("pause") { AudioPlay.status == Status.PAUSE && AudioPlayService.pause }
            expectLock(false)
            if (checkLocks) {
                val manager = checkNotNull(context.getSystemService(NotificationManager::class.java))
                val labels = listOf(R.string.resume, R.string.stop, R.string.set_timer).map { context.getString(it) }
                lateinit var controller: MediaController
                await("paused media controls") {
                    val notice = manager.activeNotifications.firstOrNull {
                        it.id == NotificationId.AudioPlayService
                    }?.notification ?: return@await false
                    if (notice.actions?.map { it.title.toString() } != labels) return@await false
                    @Suppress("DEPRECATION")
                    val token = notice.extras.getParcelable<MediaSession.Token>(Notification.EXTRA_MEDIA_SESSION)
                        ?: return@await false
                    controller = MediaController(context, token)
                    controller.playbackState?.state == PlaybackState.STATE_PAUSED
                }
                val playback = checkNotNull(controller.playbackState)
                assertEquals(context.packageName, controller.packageName)
                assertEquals(listOf("Stop", "Timer"), playback.customActions.map { it.action })
                assertEquals(chapter.title, controller.metadata?.getString(MediaMetadata.METADATA_KEY_TITLE))
                check(playback.actions and PlaybackState.ACTION_SEEK_TO != 0L)
                controller.transportControls.seekTo(11000L)
                await("system seek") { AudioPlay.durChapterPos == 11000 && controller.playbackState?.position == 11000L }
            }
            scenario.onActivity { AudioPlay.adjustProgress(12345) }
            await("seek") { appDb.bookDao.getBook(url)?.durChapterPos == 12345 }
            expectVisible(context.getString(R.string.audio_play))
            clickLabel(context.getString(R.string.audio_play))
            await("resume") { AudioPlay.status == Status.PLAY && AudioPlay.durChapterPos in 12346..60000 }
            expectLock(true)
            if (checkLocks) {
                fun press(key: Int) {
                    scenario.onActivity {
                        val event = Intent(Intent.ACTION_MEDIA_BUTTON)
                            .putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(KeyEvent.ACTION_DOWN, key))
                        MediaButtonReceiver.handleIntent(it, event)
                    }
                }
                press(KeyEvent.KEYCODE_MEDIA_PLAY)
                val position = AudioPlay.durChapterPos
                await("headset play while already playing") {
                    AudioPlay.status == Status.PLAY && AudioPlay.durChapterPos > position
                }
                press(KeyEvent.KEYCODE_MEDIA_PAUSE)
                await("headset pause") { AudioPlay.status == Status.PAUSE && AudioPlayService.pause }
                press(KeyEvent.KEYCODE_MEDIA_PAUSE)
                instrumentation.waitForIdleSync()
                expectLock(false)
                assertEquals(Status.PAUSE, AudioPlay.status)
                press(KeyEvent.KEYCODE_MEDIA_PLAY)
                await("headset resume") { AudioPlay.status == Status.PLAY && !AudioPlayService.pause }
                press(KeyEvent.KEYCODE_MEDIA_STOP)
            } else {
                scenario.onActivity { AudioPlay.stop() }
            }
            await("stop") { !AudioPlayService.isRun && AudioPlay.status == Status.STOP }
            expectLock(false)
            assertEquals(120000L, appDb.bookChapterDao.getChapter(url, 0)?.end)
            await("save") { appDb.bookDao.getBook(url)?.durChapterPos == AudioPlay.durChapterPos }
            if (InstrumentationRegistry.getArguments().getString("phase") == "warm") {
                val position = AudioPlay.durChapterPos
                check(position in 12346..119999)
                context.filesDir.resolve("ci-audio-position").writeText("$url\n$position")
                retain = true
            }
        }
    } finally {
        AudioPlay.stop()
        if (checkLocks) {
            if (original == null) prefs.edit().remove(key).apply() else context.putPrefBoolean(key, original)
        }
        if (!retain) {
            appDb.bookChapterDao.delByBook(url)
            appDb.bookDao.delete(book)
        }
        appDb.bookSourceDao.delete(source)
        BookHelp.clearCache(book)
    }
}
