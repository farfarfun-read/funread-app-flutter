package com.farfarfun.funread.receiver

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.view.KeyEvent
import com.farfarfun.funread.api.MediaAction
import com.farfarfun.funread.api.MediaCommand
import com.farfarfun.funread.api.mediaButton
import com.farfarfun.funread.api.playbackKey
import com.farfarfun.funread.api.readerSession
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.help.LifecycleHelp
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.book.isNotShelf
import com.farfarfun.funread.model.AudioPlay
import com.farfarfun.funread.model.ReadAloud
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.service.AudioPlayService
import com.farfarfun.funread.service.BaseReadAloudService
import com.farfarfun.funread.ui.book.audio.AudioPlayActivity
import com.farfarfun.funread.ui.book.read.ReadBookActivity
import com.farfarfun.funread.utils.getPrefBoolean
import com.farfarfun.funread.utils.postEvent
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class MediaButtonReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val previous = restore
        if (!handleIntent(context, intent)) return
        if (isOrderedBroadcast) abortBroadcast()
        val work = restore ?: return
        if (work !== previous && work.isActive) {
            val pending = goAsync()
            work.invokeOnCompletion { pending?.finish() }
        }
    }

    companion object {
        private val scope = MainScope()
        private var restore: Job? = null
        private var request = 0L

        fun handleIntent(context: Context, intent: Intent): Boolean {
            if (intent.action != Intent.ACTION_MEDIA_BUTTON) return false
            @Suppress("DEPRECATION")
            val event = intent.getParcelableExtra<KeyEvent>(Intent.EXTRA_KEY_EVENT) ?: return false
            val audio = when (context) {
                is AudioPlayService -> true
                is BaseReadAloudService -> false
                else -> !BaseReadAloudService.isRun && (AudioPlayService.isRun ||
                    LifecycleHelp.isExistActivity(AudioPlayActivity::class.java))
            }
            val chapters = context.getPrefBoolean(PreferKey.mediaButtonPerNext, false)
            val command = playbackKey(event.action, event.keyCode, event.repeatCount, chapters, audio)
            val running = if (audio) AudioPlayService.isRun else BaseReadAloudService.isRun
            val paused = if (audio) AudioPlayService.pause else BaseReadAloudService.pause
            if (command == MediaCommand.Play && !running && restore?.isActive == true) return true
            // v1.3.1 consumes a media key even when its release requires no playback action.
            // A release or repeat must also leave the initial press's pending restore alone.
            if (command != MediaCommand.Ignore) cancelRestore()
            when (command) {
                MediaCommand.Ignore -> Unit
                MediaCommand.PrevChapter -> when {
                    audio -> AudioPlay.prev()
                    running -> ReadAloud.prevChapter(context)
                    else -> ReadBook.moveToPrevChapter(true)
                }
                MediaCommand.NextChapter -> when {
                    audio -> AudioPlay.next()
                    running -> ReadAloud.nextChapter(context)
                    else -> ReadBook.moveToNextChapter(true)
                }
                MediaCommand.PrevParagraph -> ReadAloud.prevParagraph(context)
                MediaCommand.NextParagraph -> ReadAloud.nextParagraph(context)
                MediaCommand.Stop -> if (audio) AudioPlay.stop() else ReadAloud.stop(context)
                MediaCommand.Pause -> if (audio) AudioPlay.pause(context) else ReadAloud.pause(context)
                MediaCommand.Play, MediaCommand.Toggle -> when {
                    !running -> readAloud(context)
                    paused -> if (audio) AudioPlay.resume(context) else ReadAloud.resume(context)
                    command == MediaCommand.Toggle -> if (audio) AudioPlay.pause(context) else ReadAloud.pause(context)
                    else -> Unit
                }
            }
            return true
        }

        private fun cancelRestore() {
            request++
            restore?.cancel()
            restore = null
        }

        fun readAloud(context: Context, isMediaKey: Boolean = true) {
            cancelRestore()
            fun state(running: Boolean, paused: Boolean) = if (!running) 0 else if (paused) 2 else 1
            val speech = state(BaseReadAloudService.isRun, BaseReadAloudService.pause)
            val audio = state(AudioPlayService.isRun, AudioPlayService.pause)
            val reader = LifecycleHelp.isExistActivity(ReadBookActivity::class.java) ||
                LifecycleHelp.isExistActivity(AudioPlayActivity::class.java)
            when (mediaButton(speech, audio, isMediaKey, AppConfig.readAloudByMediaButton, reader,
                AppConfig.mediaButtonOnExit, LifecycleHelp.activitySize() > 0)) {
                MediaAction.Ignore -> return
                MediaAction.PauseBoth -> {
                    ReadAloud.pause(context)
                    AudioPlay.pause(context)
                }
                MediaAction.ResumeBoth -> {
                    ReadAloud.resume(context)
                    AudioPlay.resume(context)
                }
                MediaAction.PauseAudio -> AudioPlay.pause(context)
                MediaAction.ResumeAudio -> AudioPlay.resume(context)
                MediaAction.NotifyReader -> postEvent(EventBus.MEDIA_BUTTON, true)
                MediaAction.Start -> restoreSpeech()
            }
        }

        private fun restoreSpeech() {
            val generation = request
            restore = scope.launch {
                try {
                    val previous = ReadBook.book
                    val session = if (previous == null) withContext(IO) { readerSession(null) } else null
                    val book = previous ?: session?.book ?: return@launch
                    fun current() = request == generation && !AudioPlayService.isRun && !BaseReadAloudService.isRun
                    if (!current() || ReadBook.book !== previous) return@launch
                    if (session != null) ReadBook.open(session, !book.isNotShelf, jump = false)
                    val index = ReadBook.durChapterIndex
                    fun start() {
                        if (current() && ReadBook.book === book && ReadBook.durChapterIndex == index) {
                            ReadBook.readAloud()
                        }
                    }
                    if (ReadBook.curTextChapter?.isCompleted == true) start()
                    else ReadBook.loadContent(false, ::start)
                } catch (error: Exception) {
                    ensureActive()
                    AppLog.put("恢复朗读失败", error)
                }
            }
        }
    }
}
