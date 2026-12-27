package com.farfarfun.funread

import android.content.Intent
import android.view.KeyEvent
import androidx.test.platform.app.InstrumentationRegistry
import com.farfarfun.funread.api.AudioTrack
import com.farfarfun.funread.api.ChapterPurchase
import com.farfarfun.funread.api.SpeechControl
import com.farfarfun.funread.api.confirmedPurchase
import com.farfarfun.funread.api.openAudioBook
import com.farfarfun.funread.api.readerSession
import com.farfarfun.funread.api.speechControl
import com.farfarfun.funread.api.MediaCommand
import com.farfarfun.funread.api.audioSeek
import com.farfarfun.funread.api.playbackKey
import com.farfarfun.funread.api.playbackMinutes
import com.farfarfun.funread.api.playbackRate
import com.farfarfun.funread.api.resolveAudioUrl
import com.farfarfun.funread.constant.BookSourceType
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.rule.ContentRule
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.receiver.MediaButtonReceiver
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue

internal fun checkPlaybackControls() {
    fun command(key: Int, audio: Boolean = false, chapters: Boolean = false) =
        playbackKey(KeyEvent.ACTION_DOWN, key, 0, chapters, audio)
    assertEquals(MediaCommand.Play, command(KeyEvent.KEYCODE_MEDIA_PLAY))
    assertEquals(MediaCommand.Pause, command(KeyEvent.KEYCODE_MEDIA_PAUSE))
    assertEquals(MediaCommand.Stop, command(KeyEvent.KEYCODE_MEDIA_STOP))
    assertEquals(MediaCommand.Toggle, command(KeyEvent.KEYCODE_HEADSETHOOK))
    assertEquals(MediaCommand.Toggle, command(KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE))
    assertEquals(MediaCommand.Ignore, command(KeyEvent.KEYCODE_UNKNOWN))
    assertEquals(MediaCommand.Ignore, playbackKey(KeyEvent.ACTION_UP, KeyEvent.KEYCODE_MEDIA_PLAY, 0, true, true))
    assertEquals(MediaCommand.Ignore, playbackKey(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_HEADSETHOOK, 1, false, false))
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    instrumentation.runOnMainSync {
        val context = instrumentation.targetContext
        val intent = Intent(Intent.ACTION_MEDIA_BUTTON)
        assertFalse(MediaButtonReceiver.handleIntent(context, intent))
        for (event in listOf(
            KeyEvent(KeyEvent.ACTION_UP, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE),
            KeyEvent(KeyEvent.ACTION_UP, KeyEvent.KEYCODE_MEDIA_NEXT),
            KeyEvent(0L, 0L, KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_HEADSETHOOK, 1)
        )) {
            assertEquals(MediaCommand.Ignore, playbackKey(event.action, event.keyCode, event.repeatCount, false, false))
            intent.putExtra(Intent.EXTRA_KEY_EVENT, event)
            assertTrue(MediaButtonReceiver.handleIntent(context, intent))
        }
    }
    assertEquals(MediaCommand.PrevParagraph, command(KeyEvent.KEYCODE_MEDIA_PREVIOUS))
    assertEquals(MediaCommand.NextParagraph, command(KeyEvent.KEYCODE_MEDIA_NEXT))
    assertEquals(MediaCommand.PrevChapter, command(KeyEvent.KEYCODE_MEDIA_PREVIOUS, audio = true))
    assertEquals(MediaCommand.NextChapter, command(KeyEvent.KEYCODE_MEDIA_NEXT, chapters = true))
    assertEquals(SpeechControl.Start, speechControl(false, false, false, true))
    assertEquals(SpeechControl.StartAtVisibleLine, speechControl(false, false, true, false))
    assertEquals(SpeechControl.StartAtVisibleLine, speechControl(true, true, true, true))
    assertEquals(SpeechControl.Resume, speechControl(true, true, true, false))
    assertEquals(SpeechControl.Pause, speechControl(true, false, true, true))
    assertEquals(78, audioSeek(Long.MIN_VALUE, 80, 78))
    assertEquals(80, audioSeek(Long.MAX_VALUE, 80))
    assertEquals(Int.MAX_VALUE, audioSeek(Long.MAX_VALUE, 0))
    assertEquals(0, playbackMinutes(-1))
    assertEquals(180, playbackMinutes(Int.MAX_VALUE))
    assertEquals(1f, playbackRate(1f, Float.NaN), 0f)
    assertEquals(1f, playbackRate(1f, -2f), 0f)
    assertEquals(1.5f, playbackRate(1f, 0.5f), 0f)

    val origin = "https://ci-playback.invalid"
    val book = Book(bookUrl = "$origin/book", origin = origin, type = BookType.audio,
        name = "CI Playback Controls", author = "CI")
    val source = BookSource(bookSourceUrl = origin, bookSourceName = book.name,
        bookSourceType = BookSourceType.audio, ruleContent = ContentRule(content = "@CSS:audio@src"))
    val chapter = BookChapter(bookUrl = book.bookUrl, title = "Chapter 1", url = "$origin/one")
    val next = chapter.copy(url = "$origin/two")
    val url = "$origin/audio.wav"
    val track = AudioTrack(book, chapter, url)
    assertTrue(track.matches(book, chapter, 0, url))
    assertFalse(track.matches(book.copy(bookUrl = "$origin/other"), chapter, 0, url))
    assertFalse(track.matches(book.copy(type = BookType.text), chapter, 0, url))
    assertFalse(track.matches(book.copy(origin = "other"), chapter, 0, url))
    assertFalse(track.matches(book, next, 0, url))
    assertFalse(track.matches(book, chapter, 1, url))
    assertFalse(track.matches(book, chapter, 0, "$url?new"))

    val books = appDb.bookDao
    val sources = appDb.bookSourceDao
    val chapters = appDb.bookChapterDao
    check(books.getBook(book.bookUrl) == null && books.getBook(book.name, book.author) == null)
    check(sources.getBookSource(origin) == null)
    try {
        sources.insert(source)
        books.insert(book)
        chapters.insert(chapter)
        runBlocking {
            val opened = openAudioBook(book.bookUrl, null)
            assertEquals(1, opened.count)
            assertEquals(origin, opened.source?.bookSourceUrl)
            assertEquals(0, openAudioBook(book.bookUrl, Int.MAX_VALUE).index)
            assertEquals(chapter.url, opened.chapter?.url)
            fun cached() = BookHelp.getContent(book, chapter)
            assertEquals(url, resolveAudioUrl(book, source, chapter) { url })
            assertEquals(url, cached())
            val changedSource = runCatching {
                resolveAudioUrl(book, source, chapter) {
                    sources.insert(source.copy(header = "changed"))
                    "$url?stale"
                }
            }
            assertTrue(changedSource.exceptionOrNull() is IllegalStateException)
            assertEquals(url, cached())
            sources.insert(source)
            val changedChapter = runCatching {
                resolveAudioUrl(book, source, chapter) {
                    chapters.insert(next)
                    "$url?stale"
                }
            }
            assertTrue(changedChapter.exceptionOrNull() is IllegalStateException)
            assertEquals(next.url, chapters.getChapter(book.bookUrl, 0)?.url)
            val text = book.copy(type = BookType.text, durChapterPos = 11)
            books.update(text)
            val textSource = source.copy(bookSourceType = BookSourceType.default,
                ruleContent = ContentRule(payAction = "fixture"))
            sources.insert(textSource)
            val session = checkNotNull(readerSession(text.bookUrl))
            assertEquals(origin, session.source?.bookSourceUrl)
            assertEquals(11, session.position)
            assertTrue(session.matches(next))
            assertFalse(session.matches(chapter))
            val website = confirmedPurchase(text, next, textSource) {
                assertEquals("fixture", it)
                "$origin/checkout"
            }
            assertEquals("$origin/checkout", (website as ChapterPurchase.Website).url)
            // Simulated results only. There is no script evaluation or network traffic.
            sources.insert(textSource.copy(ruleContent = ContentRule(payAction = "changed")))
            var executed = false
            val stale = runCatching {
                confirmedPurchase(text, next, textSource) {
                    executed = true
                    "true"
                }
            }
            assertTrue(stale.exceptionOrNull() is IllegalStateException)
            assertFalse(executed)
            sources.insert(textSource)
            val moved = runCatching {
                confirmedPurchase(text, next, textSource) {
                    chapters.insert(chapter)
                    "true"
                }
            }
            assertTrue(moved.exceptionOrNull() is IllegalStateException)
            assertEquals(url, cached())
        }
    } finally {
        chapters.delByBook(book.bookUrl)
        books.delete(book)
        sources.delete(source)
        BookHelp.clearCache(book)
    }
}
