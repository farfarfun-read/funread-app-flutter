package com.farfarfun.funread.receiver

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.view.KeyEvent
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.help.LifecycleHelp
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.AudioPlay
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.model.ReadAloud
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.service.AudioPlayService
import com.farfarfun.funread.service.BaseReadAloudService
import com.farfarfun.funread.ui.book.audio.AudioPlayActivity
import com.farfarfun.funread.ui.book.read.ReadBookActivity
import com.farfarfun.funread.utils.LogUtils
import com.farfarfun.funread.utils.getPrefBoolean
import com.farfarfun.funread.utils.postEvent


/**
 * Created by GKF on 2018/1/6.
 * 监听耳机键
 */
class MediaButtonReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        if (handleIntent(context, intent) && isOrderedBroadcast) {
            abortBroadcast()
        }
    }

    internal enum class Command { Ignore, PrevChapter, NextChapter, PrevParagraph, NextParagraph, Toggle }
    internal enum class Action { Ignore, PauseBoth, ResumeBoth, PauseAudio, ResumeAudio, NotifyReader, Start }

    companion object {

        private const val TAG = "MediaButtonReceiver"

        fun handleIntent(context: Context, intent: Intent): Boolean {
            val intentAction = intent.action
            if (Intent.ACTION_MEDIA_BUTTON == intentAction) {
                @Suppress("DEPRECATION")
                val keyEvent = intent.getParcelableExtra<KeyEvent>(Intent.EXTRA_KEY_EVENT)
                    ?: return false
                val keycode: Int = keyEvent.keyCode
                val action: Int = keyEvent.action
                if (action == KeyEvent.ACTION_DOWN) {
                    LogUtils.d(TAG, "Receive mediaButton event, keycode:$keycode")
                }
                val skip = keycode == KeyEvent.KEYCODE_MEDIA_PREVIOUS || keycode == KeyEvent.KEYCODE_MEDIA_NEXT
                val chapters = action == KeyEvent.ACTION_DOWN && skip && context.getPrefBoolean("mediaButtonPerNext", false)
                when (mediaKey(action, keycode, chapters)) {
                    Command.Ignore -> Unit
                    Command.PrevChapter -> ReadBook.moveToPrevChapter(true)
                    Command.NextChapter -> ReadBook.moveToNextChapter(true)
                    Command.PrevParagraph -> ReadAloud.prevParagraph(context)
                    Command.NextParagraph -> ReadAloud.nextParagraph(context)
                    Command.Toggle -> readAloud(context)
                }
            }
            return true
        }

        internal fun mediaKey(action: Int, code: Int, chapters: Boolean): Command {
            if (NativeCore.available) return Command.entries[NativeCore.mediaKey(action, code, chapters)]
            if (action != KeyEvent.ACTION_DOWN) return Command.Ignore
            return when (code) {
                KeyEvent.KEYCODE_MEDIA_PREVIOUS -> if (chapters) Command.PrevChapter else Command.PrevParagraph
                KeyEvent.KEYCODE_MEDIA_NEXT -> if (chapters) Command.NextChapter else Command.NextParagraph
                else -> Command.Toggle
            }
        }

        internal fun mediaButton(
            speech: Int, audio: Int, key: Boolean, enabled: Boolean, reader: Boolean, canStart: Boolean
        ): Action {
            if (NativeCore.available) {
                return Action.entries[NativeCore.mediaButton(speech, audio, key, enabled, reader, canStart)]
            }
            return when {
                speech != 0 -> if (speech == 1) Action.PauseBoth else Action.ResumeBoth
                audio != 0 -> if (audio == 1) Action.PauseAudio else Action.ResumeAudio
                key && !enabled -> Action.Ignore
                reader -> Action.NotifyReader
                canStart || !key -> Action.Start
                else -> Action.Ignore
            }
        }

        fun readAloud(context: Context, isMediaKey: Boolean = true) {
            fun state(running: Boolean, paused: Boolean) = if (!running) 0 else if (paused) 2 else 1
            val speech = state(BaseReadAloudService.isRun, BaseReadAloudService.pause)
            val audio = state(AudioPlayService.isRun, AudioPlayService.pause)
            val idle = speech == 0 && audio == 0
            val enabled = idle && isMediaKey && AppConfig.readAloudByMediaButton
            val reader = idle && (!isMediaKey || enabled) && (
                LifecycleHelp.isExistActivity(ReadBookActivity::class.java) ||
                    LifecycleHelp.isExistActivity(AudioPlayActivity::class.java)
                )
            val canStart = enabled && !reader && (AppConfig.mediaButtonOnExit || LifecycleHelp.activitySize() > 0)
            when (mediaButton(speech, audio, isMediaKey, enabled, reader, canStart)) {
                Action.Ignore -> return
                Action.PauseBoth -> {
                    ReadAloud.pause(context)
                    AudioPlay.pause(context)
                }
                Action.ResumeBoth -> {
                    ReadAloud.resume(context)
                    AudioPlay.resume(context)
                }
                Action.PauseAudio -> AudioPlay.pause(context)
                Action.ResumeAudio -> AudioPlay.resume(context)
                Action.NotifyReader -> postEvent(EventBus.MEDIA_BUTTON, true)
                Action.Start -> {
                    ReadAloud.upReadAloudClass()
                    if (ReadBook.book != null) {
                        ReadBook.readAloud()
                    } else {
                        appDb.bookDao.lastReadBook?.let {
                            ReadBook.resetData(it)
                            ReadBook.clearTextChapter()
                            ReadBook.loadContent(false) {
                                ReadBook.readAloud()
                            }
                        }
                    }
                }
            }
        }
    }

}
