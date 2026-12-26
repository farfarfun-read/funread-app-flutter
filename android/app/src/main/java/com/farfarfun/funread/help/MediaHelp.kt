package com.farfarfun.funread.help

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.utils.requireSystemService
import android.content.Context
import android.media.AudioManager
import android.media.MediaPlayer
import android.support.v4.media.session.PlaybackStateCompat
import androidx.media.AudioAttributesCompat
import androidx.media.AudioFocusRequestCompat
import androidx.media.AudioManagerCompat
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.api.focusAction

object MediaHelp {

    const val MEDIA_SESSION_ACTIONS = (PlaybackStateCompat.ACTION_SKIP_TO_PREVIOUS
            or PlaybackStateCompat.ACTION_PLAY
            or PlaybackStateCompat.ACTION_PLAY_PAUSE
            or PlaybackStateCompat.ACTION_PAUSE
            or PlaybackStateCompat.ACTION_STOP
            or PlaybackStateCompat.ACTION_SKIP_TO_NEXT)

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

    fun buildAudioFocusRequestCompat(
        audioFocusChangeListener: AudioManager.OnAudioFocusChangeListener
    ): AudioFocusRequestCompat {
        val mPlaybackAttributes = AudioAttributesCompat.Builder()
            .setUsage(AudioAttributesCompat.USAGE_MEDIA)
            .setContentType(AudioAttributesCompat.CONTENT_TYPE_MUSIC)
            .build()
        return AudioFocusRequestCompat.Builder(AudioManagerCompat.AUDIOFOCUS_GAIN)
            .setAudioAttributes(mPlaybackAttributes)
            .setOnAudioFocusChangeListener(audioFocusChangeListener)
            .build()
    }


    /**
     * @return 音频焦点
     */
    fun requestFocus(focusRequest: AudioFocusRequestCompat): Boolean {
        val request = AudioManagerCompat.requestAudioFocus(appCtx.requireSystemService<AudioManager>(), focusRequest)
        return request == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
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
