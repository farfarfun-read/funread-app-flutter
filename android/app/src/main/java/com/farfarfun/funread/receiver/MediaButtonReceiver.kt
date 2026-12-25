package com.farfarfun.funread.receiver

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.view.KeyEvent
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.help.LifecycleHelp
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.AudioPlay
import com.farfarfun.funread.api.MediaCommand
import com.farfarfun.funread.api.MediaAction
import com.farfarfun.funread.api.mediaKey
import com.farfarfun.funread.api.mediaButton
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
                val chapters = context.getPrefBoolean(PreferKey.mediaButtonPerNext, false)
                when (mediaKey(action, keycode, chapters)) {
                    MediaCommand.Ignore -> Unit
                    MediaCommand.PrevChapter -> ReadBook.moveToPrevChapter(true)
                    MediaCommand.NextChapter -> ReadBook.moveToNextChapter(true)
                    MediaCommand.PrevParagraph -> ReadAloud.prevParagraph(context)
                    MediaCommand.NextParagraph -> ReadAloud.nextParagraph(context)
                    MediaCommand.Toggle -> readAloud(context)
                }
            }
            return true
        }

        fun readAloud(context: Context, isMediaKey: Boolean = true) {
            fun state(running: Boolean, paused: Boolean) = if (!running) 0 else if (paused) 2 else 1
            val speech = state(BaseReadAloudService.isRun, BaseReadAloudService.pause)
            val audio = state(AudioPlayService.isRun, AudioPlayService.pause)
            val reader = LifecycleHelp.isExistActivity(ReadBookActivity::class.java) ||
                LifecycleHelp.isExistActivity(AudioPlayActivity::class.java)
            val action = mediaButton(
                speech, audio, isMediaKey, AppConfig.readAloudByMediaButton, reader,
                AppConfig.mediaButtonOnExit, LifecycleHelp.activitySize() > 0
            )
            when (action) {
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
                MediaAction.Start -> {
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
