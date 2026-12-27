package com.farfarfun.funread.service


import com.farfarfun.funread.appCtx
import android.app.Notification
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.AudioManager
import android.os.Bundle
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import androidx.lifecycle.lifecycleScope
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseService
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.IntentAction
import com.farfarfun.funread.constant.NotificationId
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.constant.Status
import com.farfarfun.funread.help.PlaybackFocus
import com.farfarfun.funread.help.MediaHelp
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.exoplayer.ExoPlayerHelper
import com.farfarfun.funread.api.Artwork
import com.farfarfun.funread.model.AudioPlay
import com.farfarfun.funread.api.AudioStart
import com.farfarfun.funread.api.PlaybackEvent
import com.farfarfun.funread.api.audioStart
import com.farfarfun.funread.api.playbackEvent
import com.farfarfun.funread.api.AudioTrack
import com.farfarfun.funread.api.audioMillis
import com.farfarfun.funread.api.audioSeek
import com.farfarfun.funread.api.currentMediaChapter
import com.farfarfun.funread.api.playbackRate
import com.farfarfun.funread.model.analyzeRule.AnalyzeUrl
import com.farfarfun.funread.model.analyzeRule.AnalyzeUrl.Companion.getMediaItem
import com.farfarfun.funread.receiver.MediaButtonReceiver
import com.farfarfun.funread.ui.book.audio.AudioPlayActivity
import com.farfarfun.funread.utils.activityPendingIntent
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.printOnDebug
import com.farfarfun.funread.utils.servicePendingIntent
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

/**
 * 音频播放服务
 */
class AudioPlayService : BaseService(),
    AudioManager.OnAudioFocusChangeListener,
    Player.Listener {

    companion object {
        @JvmStatic
        var isRun = false
            private set

        @JvmStatic
        var pause = true
            private set

        @JvmStatic
        var timeMinute: Int = 0

        var url: String = ""
            private set

        private const val MEDIA_SESSION_ACTIONS = (PlaybackState.ACTION_PLAY
                or PlaybackState.ACTION_PAUSE
                or PlaybackState.ACTION_PLAY_PAUSE
                or PlaybackState.ACTION_STOP
                or PlaybackState.ACTION_SEEK_TO)

        private const val APP_ACTION_STOP = "Stop"
        private const val APP_ACTION_TIMER = "Timer"
    }

    private lateinit var locks: PlaybackLocks
    private val focus by lazy { PlaybackFocus(this) }
    private val exoPlayer: ExoPlayer by lazy {
        ExoPlayerHelper.createHttpExoPlayer(this)
    }
    private val mediaSession by lazy { MediaSession(this, "audioPlay") }
    private var broadcastReceiver: BroadcastReceiver? = null
    private var needResumeOnAudioFocusGain = false
    private var track: AudioTrack? = null
    private var revision = -1L
    private var preparing: Job? = null
    private fun currentTrack() = revision == AudioPlay.revision && track?.matches(AudioPlay.book, AudioPlay.durChapter,
        AudioPlay.durChapterIndex, AudioPlay.durPlayUrl) == true

    private var position = AudioPlay.durChapterPos
    private val notifications = PlaybackNotification(this, NotificationId.AudioPlayService, R.string.audio, ::createNotification)
    private val sleepTimer = PlaybackTimer(this, EventBus.AUDIO_DS,
        paused = { pause }, update = { timeMinute = it },
        notifyPlayer = { notifications.refresh() }, stop = { AudioPlay.stop() })
    private var upPlayProgressJob: Job? = null
    private var playSpeed: Float = 1f
    private var cover: Bitmap =
        BitmapFactory.decodeResource(appCtx.resources, R.drawable.icon_read_book)

    override fun onCreate() {
        super.onCreate()
        locks = PlaybackLocks(this, PreferKey.audioPlayWakeLock, "funread:AudioPlayService")
        isRun = true
        exoPlayer.addListener(this)
        AudioPlay.registerService(this)
        initMediaSession()
        initBroadcastReceiver()
        upMediaSessionPlaybackState(PlaybackState.STATE_STOPPED)
        sleepTimer.set(timeMinute)
        val coverBook = AudioPlay.book
        execute(start = CoroutineStart.LAZY) {
            Artwork.bitmap(Artwork.bytes(coverBook?.getDisplayCover()))
        }.onSuccess {
            if (coverBook?.bookUrl == AudioPlay.book?.bookUrl && it.width > 16 && it.height > 16) {
                cover = it
                upMediaMetadata()
                notifications.refresh()
            }
        }.start()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        super.onStartCommand(intent, flags, startId)
        if (intent == null || AudioPlay.book == null) {
            stopSelf(startId)
            return START_NOT_STICKY
        }
        intent.action?.let { action ->
            val request = intent.getLongExtra("playRequest", AudioPlay.playRequest)
            val revision = intent.getLongExtra("track", AudioPlay.revision)
            when (action) {
                IntentAction.play, IntentAction.playNew, IntentAction.resume -> {
                    val book = AudioPlay.book
                    val chapter = AudioPlay.durChapter
                    val sourceUrl = AudioPlay.durPlayUrl
                    val valid = book != null && chapter != null && sourceUrl.isNotEmpty() &&
                        chapter.index == AudioPlay.durChapterIndex && chapter.bookUrl == book.bookUrl
                    val start = audioStart(action == IntentAction.resume, action == IntentAction.playNew,
                        request == AudioPlay.playRequest && revision == AudioPlay.revision, track != null,
                        AudioPlay.loadingTrack, valid, currentTrack() && !pause)
                    when (start) {
                        AudioStart.Ignore -> Unit
                        AudioStart.Stop -> stopSelf(startId)
                        AudioStart.Resume -> resume()
                        AudioStart.Play, AudioStart.Restart -> {
                            track = null
                            preparing?.cancel()
                            upPlayProgressJob?.cancel()
                            exoPlayer.stop()
                            position = if (start == AudioStart.Restart) 0 else AudioPlay.durChapterPos
                            this.revision = revision
                            track = AudioTrack(checkNotNull(book), checkNotNull(chapter), sourceUrl)
                            url = sourceUrl
                            play()
                        }
                    }
                }

                IntentAction.stopPlay -> {
                    keepPosition()
                    track = null
                    url = ""
                    pause = true
                    needResumeOnAudioFocusGain = false
                    locks.playing = false
                    preparing?.cancel()
                    upPlayProgressJob?.cancel()
                    exoPlayer.stop()
                    focus.release()
                    publishStatus(Status.STOP)
                    upMediaSessionPlaybackState(PlaybackState.STATE_STOPPED)
                    notifications.refresh()
                }

                IntentAction.pause -> {
                    if (!intent.hasExtra("playRequest")) AudioPlay.cancelLoading()
                    pause()
                }
                IntentAction.prev -> AudioPlay.prev()
                IntentAction.next -> AudioPlay.next()
                IntentAction.adjustSpeed -> upSpeed(intent.getFloatExtra("adjust", 1f))
                IntentAction.addTimer -> sleepTimer.add(timeMinute)
                IntentAction.setTimer -> sleepTimer.set(intent.getIntExtra("minute", 0))
                IntentAction.adjustProgress -> {
                    if (revision == AudioPlay.revision) adjustProgress(intent.getIntExtra("position", position))
                }

                IntentAction.stop -> {
                    if (!intent.hasExtra("playRequest")) AudioPlay.cancelLoading()
                    stopSelf(startId)
                }
            }
        }
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        AudioPlay.cancelLoading()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        keepPosition()
        track = null
        url = ""
        pause = true
        isRun = false
        preparing?.cancel()
        upPlayProgressJob?.cancel()
        locks.playing = false
        focus.release()
        upMediaSessionPlaybackState(PlaybackState.STATE_STOPPED)
        mediaSession.release()
        exoPlayer.removeListener(this)
        exoPlayer.release()
        unregisterReceiver(broadcastReceiver)
        publishStatus(Status.STOP)
        AudioPlay.unregisterService()
        notifications.close()
        super.onDestroy()
    }

    /**
     * 播放音频
     */
    private fun play() {
        notifications.refresh()
        needResumeOnAudioFocusGain = false
        if (!focus.acquire()) {
            locks.playing = false
            pause = true
            AudioPlay.upLoading(false)
            publishStatus(Status.PAUSE)
            upMediaSessionPlaybackState(PlaybackState.STATE_PAUSED)
            notifications.refresh()
            return
        }
        pause = false
        locks.playing = true
        val current = track ?: return
        val source = AudioPlay.bookSource ?: return
        val book = AudioPlay.book ?: return
        val chapter = AudioPlay.durChapter ?: return
        preparing?.cancel()
        preparing = lifecycleScope.launch {
            if (!currentTrack()) return@launch
            publishStatus(Status.STOP)
            upPlayProgressJob?.cancel()
            try {
                val media = withContext(IO) {
                    check(currentMediaChapter(book, source, chapter)) { "书源或音频目录已变更" }
                    AnalyzeUrl(current.url, source = source, ruleData = book, chapter = chapter,
                        coroutineContext = coroutineContext).getMediaItem()
                }
                if (current !== track || !currentTrack() || pause) return@launch
                exoPlayer.setMediaItem(media)
                exoPlayer.playWhenReady = true
                exoPlayer.seekTo(position.toLong())
                exoPlayer.prepare()
            } catch (error: Exception) {
                ensureActive()
                if (current !== track || !currentTrack()) return@launch
                AudioPlay.upLoading(false)
                AppLog.put("播放出错\n${error.localizedMessage}", error, true)
                stopSelf()
            }
        }
    }

    private fun keepPosition() {
        if (!currentTrack() || exoPlayer.playbackState == Player.STATE_IDLE) return
        position = audioSeek(exoPlayer.currentPosition, AudioPlay.durAudioSize, AudioPlay.durChapterPos)
        AudioPlay.playPositionChanged(position)
        postEvent(EventBus.AUDIO_PROGRESS, position)
    }

    /**
     * 暂停播放
     */
    private fun pause(abandonFocus: Boolean = true) {
        locks.playing = false
        try {
            pause = true
            if (abandonFocus) {
                needResumeOnAudioFocusGain = false
                focus.release()
            }
            upPlayProgressJob?.cancel()
            preparing?.cancel()
            keepPosition()
            if (exoPlayer.playWhenReady) exoPlayer.pause()
            AudioPlay.upLoading(false)
            upMediaSessionPlaybackState(PlaybackState.STATE_PAUSED)
            publishStatus(Status.PAUSE)
            notifications.refresh()
        } catch (e: Exception) {
            e.printOnDebug()
        }
    }

    /**
     * 恢复播放
     */
    private fun resume() {
        if (!pause && currentTrack()) return
        try {
            needResumeOnAudioFocusGain = false
            if (!currentTrack()) {
                AudioPlay.playButton(Status.STOP)
                return
            }
            if (exoPlayer.playbackState == Player.STATE_IDLE) {
                play()
                return
            }
            if (!focus.acquire()) return
            pause = false
            locks.playing = true
            if (!exoPlayer.isPlaying) {
                exoPlayer.play()
            }
            upPlayProgress()
            upMediaSessionPlaybackState(PlaybackState.STATE_PLAYING)
            publishStatus(Status.PLAY)
            notifications.refresh()
        } catch (e: Exception) {
            e.printOnDebug()
            stopSelf()
        }
    }

    /**
     * 调节进度
     */
    private fun adjustProgress(position: Int) {
        if (!currentTrack()) return
        this.position = audioSeek(position.toLong(), AudioPlay.durAudioSize, this.position)
        exoPlayer.seekTo(this.position.toLong())
        AudioPlay.playPositionChanged(this.position)
        postEvent(EventBus.AUDIO_PROGRESS, this.position)
        upMediaSessionPlaybackState(if (pause) PlaybackState.STATE_PAUSED else PlaybackState.STATE_PLAYING)
    }

    /**
     * 调节速度
     */
    private fun upSpeed(adjust: Float) {
        kotlin.runCatching {
            val requested = playbackRate(playSpeed, adjust)
            if (requested == playSpeed) return
            exoPlayer.setPlaybackSpeed(requested)
            playSpeed = exoPlayer.playbackParameters.speed
            postEvent(EventBus.AUDIO_SPEED, playSpeed)
            upMediaSessionPlaybackState(if (pause) PlaybackState.STATE_PAUSED else PlaybackState.STATE_PLAYING)
        }
    }

    /**
     * 播放状态监控
     */
    private fun publishStatus(status: Int) {
        AudioPlay.status = status
        postEvent(EventBus.AUDIO_STATE, status)
    }

    override fun onPlaybackStateChanged(playbackState: Int) {
        super.onPlaybackStateChanged(playbackState)
        if (!currentTrack()) return
        val event = playbackEvent(playbackState, exoPlayer.playWhenReady)
        when (event) {
            PlaybackEvent.Wait -> Unit
            PlaybackEvent.Playing, PlaybackEvent.Paused -> {
                AudioPlay.upLoading(false)
                publishStatus(if (event == PlaybackEvent.Playing) Status.PLAY else Status.PAUSE)
                postEvent(EventBus.AUDIO_SIZE, audioMillis(exoPlayer.duration, AudioPlay.durAudioSize))
                upMediaMetadata()
                if (exoPlayer.playWhenReady) upPlayProgress()
                AudioPlay.saveDurChapter(exoPlayer.duration)
            }

            PlaybackEvent.Ended -> {
                locks.playing = false
                // 结束
                upPlayProgressJob?.cancel()
                AudioPlay.playPositionChanged(audioMillis(exoPlayer.duration, AudioPlay.durChapterPos))
                AudioPlay.next()
            }
        }
        notifications.refresh()
    }

    private fun upMediaMetadata() {
        val metadata = MediaMetadata.Builder()
            .putBitmap(MediaMetadata.METADATA_KEY_ART, cover)
            .putText(MediaMetadata.METADATA_KEY_TITLE, AudioPlay.durChapter?.title ?: "null")
            .putText(MediaMetadata.METADATA_KEY_ARTIST, AudioPlay.book?.name ?: "null")
            .putText(MediaMetadata.METADATA_KEY_ALBUM, AudioPlay.book?.author ?: "null")
            .putLong(MediaMetadata.METADATA_KEY_DURATION, exoPlayer.duration)
            .build()
        mediaSession.setMetadata(metadata)
    }

    /**
     * 播放错误事件
     */
    override fun onPlayerError(error: PlaybackException) {
        super.onPlayerError(error)
        if (!currentTrack()) return
        keepPosition()
        pause = true
        needResumeOnAudioFocusGain = false
        upPlayProgressJob?.cancel()
        locks.playing = false
        focus.release()
        upMediaSessionPlaybackState(PlaybackState.STATE_STOPPED)
        notifications.refresh()
        publishStatus(Status.STOP)
        AudioPlay.upLoading(false)
        val errorMsg = "音频播放出错\n${error.errorCodeName} ${error.errorCode}"
        AppLog.put(errorMsg, error)
        toastOnUi(errorMsg)
    }

    /**
     * 每隔1秒发送播放进度
     */
    private fun upPlayProgress() {
        upPlayProgressJob?.cancel()
        upPlayProgressJob = lifecycleScope.launch {
            while (isActive && currentTrack()) {
                //更新buffer位置
                AudioPlay.playPositionChanged(audioMillis(exoPlayer.currentPosition, AudioPlay.durChapterPos))
                postEvent(EventBus.AUDIO_BUFFER_PROGRESS, audioMillis(exoPlayer.bufferedPosition))
                postEvent(EventBus.AUDIO_PROGRESS, AudioPlay.durChapterPos)
                postEvent(EventBus.AUDIO_SIZE, audioMillis(exoPlayer.duration, AudioPlay.durAudioSize))
                upMediaSessionPlaybackState(PlaybackState.STATE_PLAYING)
                delay(1000)
            }
        }
    }

    /**
     * 更新媒体状态
     */
    private fun upMediaSessionPlaybackState(state: Int) {
        var actions = MEDIA_SESSION_ACTIONS
        val navigation = AudioPlay.navigation
        if (navigation and 1 != 0) actions = actions or PlaybackState.ACTION_SKIP_TO_PREVIOUS
        if (navigation and 2 != 0) actions = actions or PlaybackState.ACTION_SKIP_TO_NEXT
        val speed = if (state == PlaybackState.STATE_PLAYING) playSpeed else 0f
        mediaSession.setPlaybackState(
            PlaybackState.Builder()
                .setActions(actions)
                .setState(state, exoPlayer.currentPosition, speed)
                .setBufferedPosition(exoPlayer.bufferedPosition)
                .addCustomAction(
                    APP_ACTION_STOP,
                    getString(R.string.stop),
                    R.drawable.ic_stop_black_24dp
                )
                .addCustomAction(
                    APP_ACTION_TIMER,
                    getString(R.string.set_timer),
                    R.drawable.ic_time_add_24dp
                )
                .build()
        )
    }

    /**
     * 初始化MediaSession, 注册多媒体按钮
     */
    private fun initMediaSession() {
        mediaSession.setCallback(object : MediaSession.Callback() {
            override fun onSeekTo(pos: Long) {
                if (!currentTrack()) return
                adjustProgress(audioSeek(pos, AudioPlay.durAudioSize, position))
            }

            override fun onMediaButtonEvent(mediaButtonEvent: Intent): Boolean {
                return MediaButtonReceiver.handleIntent(this@AudioPlayService, mediaButtonEvent)
            }

            override fun onPlay() {
                if (pause) resume()
            }

            override fun onPause() = AudioPlay.pause(this@AudioPlayService)

            override fun onStop() = AudioPlay.stop()

            override fun onSkipToPrevious() = AudioPlay.prev()

            override fun onSkipToNext() = AudioPlay.next()

            override fun onCustomAction(action: String, extras: Bundle?) {
                when (action) {
                    APP_ACTION_STOP -> AudioPlay.stop()
                    APP_ACTION_TIMER -> sleepTimer.add(timeMinute)
                }
            }
        })
        MediaHelp.activate(this, mediaSession)
    }

    /**
     * 断开耳机监听
     */
    private fun initBroadcastReceiver() {
        broadcastReceiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                if (AudioManager.ACTION_AUDIO_BECOMING_NOISY == intent.action) {
                    AudioPlay.cancelLoading()
                    pause()
                }
            }
        }
        val intentFilter = IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
        registerReceiver(broadcastReceiver, intentFilter)
    }

    /**
     * 音频焦点变化
     */
    override fun onAudioFocusChange(focusChange: Int) {
        when (MediaHelp.onFocusChange(focusChange, pause, needResumeOnAudioFocusGain, speech = false)) {
            AudioManager.AUDIOFOCUS_GAIN -> resume()
            AudioManager.AUDIOFOCUS_LOSS -> pause()
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                needResumeOnAudioFocusGain = true
                pause(false)
            }
        }
    }

    private fun createNotification(): Notification {
        val title = when {
            pause -> getString(R.string.audio_pause)
            timeMinute > 0 -> getString(R.string.playing_timer, timeMinute)
            else -> getString(R.string.audio_play_t)
        }
        val chapter = AudioPlay.durChapter?.title.orEmpty().ifEmpty { getString(R.string.audio_play_s) }
        val open = activityPendingIntent<AudioPlayActivity>("activity") {
            putExtra("bookUrl", AudioPlay.book?.bookUrl)
            putExtra("inBookshelf", AudioPlay.inBookshelf)
        }
        return notifications.controls("$title: ${AudioPlay.book?.name}", chapter, cover, open,
            mediaSession.sessionToken, pause) { servicePendingIntent<AudioPlayService>(it) }
    }

    /**
     * 更新通知
     */
    override fun startForegroundNotification() = notifications.start(
        AudioPlay.book?.name ?: getString(R.string.audio),
        AudioPlay.durChapter?.title ?: getString(R.string.audio_play_s)
    )
}
