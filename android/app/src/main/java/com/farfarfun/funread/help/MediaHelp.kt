package com.farfarfun.funread.help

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
import com.farfarfun.funread.model.NativeCore
import splitties.systemservices.audioManager

object MediaHelp {

    const val MEDIA_SESSION_ACTIONS = (PlaybackStateCompat.ACTION_SKIP_TO_PREVIOUS
            or PlaybackStateCompat.ACTION_REWIND
            or PlaybackStateCompat.ACTION_PLAY
            or PlaybackStateCompat.ACTION_PLAY_PAUSE
            or PlaybackStateCompat.ACTION_PAUSE
            or PlaybackStateCompat.ACTION_STOP
            or PlaybackStateCompat.ACTION_FAST_FORWARD
            or PlaybackStateCompat.ACTION_SKIP_TO_NEXT
            or PlaybackStateCompat.ACTION_SEEK_TO
            or PlaybackStateCompat.ACTION_SET_RATING
            or PlaybackStateCompat.ACTION_PLAY_FROM_MEDIA_ID
            or PlaybackStateCompat.ACTION_PLAY_FROM_SEARCH
            or PlaybackStateCompat.ACTION_SKIP_TO_QUEUE_ITEM
            or PlaybackStateCompat.ACTION_PLAY_FROM_URI
            or PlaybackStateCompat.ACTION_PREPARE
            or PlaybackStateCompat.ACTION_PREPARE_FROM_MEDIA_ID
            or PlaybackStateCompat.ACTION_PREPARE_FROM_SEARCH
            or PlaybackStateCompat.ACTION_PREPARE_FROM_URI
            or PlaybackStateCompat.ACTION_SET_REPEAT_MODE
            or PlaybackStateCompat.ACTION_SET_SHUFFLE_MODE
            or PlaybackStateCompat.ACTION_SET_CAPTIONING_ENABLED)

    internal fun focusAction(change: Int, paused: Boolean, resume: Boolean): Int {
        if (NativeCore.available) return NativeCore.focusAction(change, paused, resume)
        return when (change) {
            AudioManager.AUDIOFOCUS_GAIN -> if (resume) change else 0
            AudioManager.AUDIOFOCUS_LOSS -> change
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> if (paused) 0 else change
            else -> 0
        }
    }

    fun onFocusChange(change: Int, paused: Boolean, resume: Boolean, speech: Boolean): Int {
        if (AppConfig.ignoreAudioFocus) {
            AppLog.put(if (speech) "忽略音频焦点处理(TTS)" else "忽略音频焦点处理(有声)")
            return 0
        }
        val action = focusAction(change, paused, resume)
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
        val request = AudioManagerCompat.requestAudioFocus(audioManager, focusRequest)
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
