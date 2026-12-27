package com.farfarfun.funread.help

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.utils.requireSystemService
import android.content.Context
import android.media.AudioManager
import android.media.MediaPlayer
import android.content.ComponentName
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import com.farfarfun.funread.receiver.MediaButtonReceiver
import com.farfarfun.funread.utils.broadcastPendingIntent
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.api.focusAction

object MediaHelp {

    const val MEDIA_SESSION_ACTIONS = (PlaybackState.ACTION_SKIP_TO_PREVIOUS
            or PlaybackState.ACTION_PLAY
            or PlaybackState.ACTION_PLAY_PAUSE
            or PlaybackState.ACTION_PAUSE
            or PlaybackState.ACTION_STOP
            or PlaybackState.ACTION_SKIP_TO_NEXT)

    fun onFocusChange(change: Int, paused: Boolean, resume: Boolean, speech: Boolean): Int {
        val ignore = AppConfig.ignoreAudioFocus
        val action = focusAction(change, paused, resume, ignore)
        if (ignore) {
            AppLog.put(if (speech) "忽略音频焦点处理(TTS)" else "忽略音频焦点处理(有声)")
            return action
        }
        val verb = if (speech) "朗读" else "播放"
        when (change) {
            AudioManager.AUDIOFOCUS_GAIN -> AppLog.put(if (action == 0) "音频焦点获得" else "音频焦点获得,继续$verb")
            AudioManager.AUDIOFOCUS_LOSS -> AppLog.put("音频焦点丢失,暂停$verb")
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> AppLog.put("音频焦点暂时丢失并会很快再次获得,暂停$verb")
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> AppLog.put("音频焦点短暂丢失,不做处理")
        }
        return action
    }

    @Suppress("DEPRECATION")
    fun activate(context: Context, session: MediaSession) {
        if (Build.VERSION.SDK_INT < 26) {
            session.setFlags(MediaSession.FLAG_HANDLES_MEDIA_BUTTONS or MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS)
        }
        if (Build.VERSION.SDK_INT >= 31) {
            session.setMediaButtonBroadcastReceiver(ComponentName(context, MediaButtonReceiver::class.java))
        } else {
            session.setMediaButtonReceiver(context.broadcastPendingIntent<MediaButtonReceiver>(Intent.ACTION_MEDIA_BUTTON))
        }
        session.isActive = true
    }

    /**
     * 播放静音音频,用来获取音频焦点
     */
    fun playSilentSound(mContext: Context) {
        kotlin.runCatching {
            // Stupid Android 8 "Oreo" hack to make media buttons work
            val mMediaPlayer = MediaPlayer.create(mContext, R.raw.silent_sound)
            mMediaPlayer.setOnCompletionListener { mMediaPlayer.release() }
            mMediaPlayer.start()
        }
    }
}

@Suppress("DEPRECATION")
internal class PlaybackFocus(private val listener: AudioManager.OnAudioFocusChangeListener) {
    private val manager = appCtx.requireSystemService<AudioManager>()
    private val request = if (Build.VERSION.SDK_INT >= 26) {
        AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
            .setOnAudioFocusChangeListener(listener)
            .build()
    } else null

    fun acquire(): Boolean {
        if (AppConfig.ignoreAudioFocus) return true
        val result = if (Build.VERSION.SDK_INT >= 26) manager.requestAudioFocus(checkNotNull(request))
            else manager.requestAudioFocus(listener, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN)
        return result == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
    }

    fun release() {
        if (Build.VERSION.SDK_INT >= 26) manager.abandonAudioFocusRequest(checkNotNull(request))
        else manager.abandonAudioFocus(listener)
    }
}
