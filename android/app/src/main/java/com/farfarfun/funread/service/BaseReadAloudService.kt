@file:Suppress("DEPRECATION")

package com.farfarfun.funread.service

import android.annotation.SuppressLint
import android.view.KeyEvent
import com.farfarfun.funread.api.MediaCommand
import com.farfarfun.funread.api.mediaKey
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.AudioManager
import android.os.Bundle
import android.support.v4.media.session.MediaSessionCompat
import android.support.v4.media.session.PlaybackStateCompat
import android.telephony.PhoneStateListener
import android.telephony.TelephonyManager
import androidx.annotation.CallSuper
import androidx.core.app.NotificationCompat
import androidx.lifecycle.lifecycleScope
import androidx.media.AudioFocusRequestCompat
import androidx.media.AudioManagerCompat
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseService
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.IntentAction
import com.farfarfun.funread.constant.NotificationId
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.constant.Status
import com.farfarfun.funread.help.MediaHelp
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.glide.ImageLoader
import com.farfarfun.funread.lib.permission.Permissions
import com.farfarfun.funread.lib.permission.PermissionsCompat
import com.farfarfun.funread.model.ReadAloud
import com.farfarfun.funread.api.changeSpeechOnCall
import com.farfarfun.funread.api.speechPlayback
import com.farfarfun.funread.api.SpeechMove
import com.farfarfun.funread.api.speechMove
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.receiver.MediaButtonReceiver
import com.farfarfun.funread.ui.book.read.ReadBookActivity
import com.farfarfun.funread.ui.book.read.page.entities.TextChapter
import com.farfarfun.funread.utils.LogUtils
import com.farfarfun.funread.utils.activityPendingIntent
import com.farfarfun.funread.utils.broadcastPendingIntent
import com.farfarfun.funread.utils.getPrefBoolean
import com.farfarfun.funread.utils.observeEvent
import com.farfarfun.funread.utils.observeSharedPreferences
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers.Main
import kotlinx.coroutines.launch
import splitties.init.appCtx
import splitties.systemservices.audioManager
import splitties.systemservices.telephonyManager

/**
 * 朗读服务
 */
abstract class BaseReadAloudService : BaseService(),
    AudioManager.OnAudioFocusChangeListener {

    companion object {
        @JvmStatic
        var isRun = false
            private set

        @JvmStatic
        var pause = true
            private set

        @JvmStatic
        var timeMinute: Int = 0
            private set

        fun isPlay(): Boolean {
            return isRun && !pause
        }

        private const val TAG = "BaseReadAloudService"

    }

    private lateinit var locks: PlaybackLocks
    private val mFocusRequest: AudioFocusRequestCompat by lazy {
        MediaHelp.buildAudioFocusRequestCompat(this)
    }
    private val mediaSessionCompat: MediaSessionCompat by lazy {
        MediaSessionCompat(this, "readAloud")
    }
    private val phoneStateListener by lazy {
        ReadAloudPhoneStateListener()
    }
    internal var contentList = emptyList<String>()
    private var entries = IntArray(0)
    internal var nowSpeak: Int = 0
    internal var readAloudNumber: Int = 0
    internal var textChapter: TextChapter? = null
    internal var pageIndex = 0
    private var needResumeOnAudioFocusGain = false
    private var needResumeOnCallStateIdle = false
    private var registeredPhoneStateListener = false
    private val notifications = PlaybackNotification(this, NotificationId.ReadAloudService, R.string.read_aloud, ::createNotification)
    private val sleepTimer = PlaybackTimer(this, EventBus.READ_ALOUD_DS,
        paused = { pause }, update = { timeMinute = it },
        notifyPlayer = { notifications.refresh() }, stop = { ReadAloud.stop(this) })
    private var cover: Bitmap =
        BitmapFactory.decodeResource(appCtx.resources, R.drawable.icon_read_book)
    var pageChanged = false
    private var toLast = false
    var paragraphStartPos = 0
    var readAloudByPage = false
        private set
    private var waitNewReadAloud = true
    private var speechRequest = 0L

    private val broadcastReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (AudioManager.ACTION_AUDIO_BECOMING_NOISY == intent.action) {
                pauseReadAloud()
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        locks = PlaybackLocks(this, PreferKey.readAloudWakeLock, "funread:ReadAloudService")
        isRun = true
        pause = false
        observeLiveBus()
        initMediaSession()
        initBroadcastReceiver()
        initPhoneStateListener()
        upMediaSessionPlaybackState(PlaybackStateCompat.STATE_PLAYING)
        sleepTimer.set(AppConfig.ttsTimer)
        if (AppConfig.ttsTimer > 0) {
            toastOnUi("朗读定时 ${AppConfig.ttsTimer} 分钟")
        }
        val coverBook = ReadBook.book
        execute(start = CoroutineStart.LAZY) {
            ImageLoader
                .loadBitmap(this@BaseReadAloudService, coverBook?.getDisplayCover())
                .submit()
                .get()
        }.onSuccess {
            if (coverBook?.bookUrl == ReadBook.book?.bookUrl && it.width > 16 && it.height > 16) {
                cover = it
                notifications.refresh()
            }
        }.start()
    }

    fun observeLiveBus() {
        observeEvent<Bundle>(EventBus.READ_ALOUD_PLAY) {
            val play = it.getBoolean("play")
            val pageIndex = it.getInt("pageIndex")
            val startPos = it.getInt("startPos")
            newReadAloud(play, pageIndex, startPos)
        }
        observeSharedPreferences { _, key ->
            when (key) {
                PreferKey.systemMediaControlCompatibilityChange -> {
                    notifications.refresh()
                }
                PreferKey.ignoreAudioFocus,
                PreferKey.pauseReadAloudWhilePhoneCalls -> {
                    initPhoneStateListener()
                }
            }
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        locks.playing = false
        isRun = false
        pause = true
        abandonFocus()
        unregisterReceiver(broadcastReceiver)
        postEvent(EventBus.ALOUD_STATE, Status.STOP)
        upMediaSessionPlaybackState(PlaybackStateCompat.STATE_STOPPED)
        mediaSessionCompat.release()
        ReadBook.uploadProgress()
        unregisterPhoneStateListener(phoneStateListener)
        notifications.close()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        super.onStartCommand(intent, flags, startId)
        if (intent == null || ReadBook.book == null) {
            stopSelf(startId)
            return START_NOT_STICKY
        }
        when (intent.action) {
            IntentAction.play -> newReadAloud(
                intent.getBooleanExtra("play", true),
                intent.getIntExtra("pageIndex", ReadBook.durPageIndex),
                intent.getIntExtra("startPos", 0)
            )

            IntentAction.pause -> pauseReadAloud()
            IntentAction.resume -> if (pause) resumeReadAloud()
            IntentAction.upTtsSpeechRate -> upSpeechRate(true)
            IntentAction.prevParagraph -> prevP()
            IntentAction.nextParagraph -> nextP()
            IntentAction.prev -> prevChapter()
            IntentAction.next -> nextChapter()
            IntentAction.addTimer -> sleepTimer.add(timeMinute)
            IntentAction.setTimer -> sleepTimer.set(intent.getIntExtra("minute", 0))
            IntentAction.stop -> {
                speechRequest++
                stopSelf(startId)
            }
        }
        return START_NOT_STICKY
    }

    private fun newReadAloud(play: Boolean, pageIndex: Int, startPos: Int) {
        val request = ++speechRequest
        val chapter = ReadBook.curTextChapter ?: return
        val last = toLast
        val split = getPrefBoolean(PreferKey.readAloudByPage)
        execute(start = CoroutineStart.LAZY) {
            speechPlayback(chapter, pageIndex, startPos, split, last)
        }.onSuccess { batch ->
            if (request != speechRequest || chapter !== ReadBook.curTextChapter || batch == null) return@onSuccess
            this@BaseReadAloudService.pageIndex = pageIndex
            textChapter = chapter
            readAloudByPage = split
            contentList = batch.content
            entries = batch.entries
            readAloudNumber = batch.position
            nowSpeak = batch.index
            paragraphStartPos = batch.offset
            toLast = false
            waitNewReadAloud = false
            if (play) play() else pageChanged = true
        }.onError {
            if (request == speechRequest && chapter === ReadBook.curTextChapter) {
                pauseReadAloud()
                AppLog.put("启动朗读出错\n${it.localizedMessage}", it, true)
            }
        }.start()
    }

    open fun play() {
        isRun = true
        resumeReadAloudInternal()
    }

    abstract fun playStop()

    @CallSuper
    open fun pauseReadAloud(abandonFocus: Boolean = true) {
        speechRequest++
        locks.playing = false
        pause = true
        if (abandonFocus) {
            needResumeOnCallStateIdle = false
            needResumeOnAudioFocusGain = false
            abandonFocus()
        }
        notifications.refresh()
        upMediaSessionPlaybackState(PlaybackStateCompat.STATE_PAUSED)
        postEvent(EventBus.ALOUD_STATE, Status.PAUSE)
        ReadBook.uploadProgress()
    }

    @CallSuper
    open fun resumeReadAloud() {
        resumeReadAloudInternal()
    }

    private fun resumeReadAloudInternal() {
        locks.playing = true
        pause = false
        needResumeOnAudioFocusGain = false
        needResumeOnCallStateIdle = false
        notifications.refresh()
        upMediaSessionPlaybackState(PlaybackStateCompat.STATE_PLAYING)
        postEvent(EventBus.ALOUD_STATE, Status.PLAY)
    }

    abstract fun upSpeechRate(reset: Boolean = false)

    fun upTtsProgress(progress: Int) {
        val chapter = textChapter ?: return
        lifecycleScope.launch(Main.immediate) {
            if (chapter !== ReadBook.curTextChapter || chapter !== textChapter || progress < 0) return@launch
            if (ReadBook.durChapterPos != progress) {
                ReadBook.durChapterPos = progress
                ReadBook.saveRead(pageChanged = true)
            }
            postEvent(EventBus.TTS_PROGRESS, progress)
        }
    }

    private fun prevP() { moveSpeech(SpeechMove.PREVIOUS) }

    private fun nextP() { moveSpeech(SpeechMove.NEXT) }

    internal fun moveSpeech(mode: SpeechMove): Boolean {
        if (waitNewReadAloud) return false
        val chapter = textChapter ?: return false
        if (chapter !== ReadBook.curTextChapter) return false
        val page = chapter.getReadLength(pageIndex)
        val next = chapter.getPage(pageIndex + 1)?.chapterPosition ?: -1
        val (index, position, turn, change) = speechMove(entries, mode, nowSpeak,
            readAloudNumber, paragraphStartPos, page, next) ?: return false
        if (change != 0) {
            waitNewReadAloud = true
            toLast = change < 0
            if (toLast) {
                if (!ReadBook.moveToPrevChapter(true)) {
                    waitNewReadAloud = false
                    toLast = false
                }
            } else {
                readAloudNumber = position
                nextChapter()
            }
            return false
        }
        val manual = mode == SpeechMove.PREVIOUS || mode == SpeechMove.NEXT
        if (manual) playStop()
        nowSpeak = index
        readAloudNumber = position
        paragraphStartPos = 0
        pageIndex += turn
        when (turn) {
            -1 -> ReadBook.moveToPrevPage()
            1 -> ReadBook.moveToNextPage()
        }
        if (manual) {
            upTtsProgress(position + 1)
            play()
        }
        return true
    }

    /**
     * 请求音频焦点
     * @return 音频焦点
     */
    fun requestFocus(): Boolean {
        if (AppConfig.ignoreAudioFocus) {
            return true
        }
        val requestFocus = MediaHelp.requestFocus(mFocusRequest)
        if (!requestFocus) {
            pauseReadAloud(false)
            toastOnUi("未获取到音频焦点")
        }
        return requestFocus
    }

    /**
     * 放弃音频焦点
     */
    private fun abandonFocus() {
        AudioManagerCompat.abandonAudioFocusRequest(audioManager, mFocusRequest)
    }

    /**
     * 更新媒体状态
     */
    private fun upMediaSessionPlaybackState(state: Int) {
        mediaSessionCompat.setPlaybackState(
            PlaybackStateCompat.Builder()
                .setActions(MediaHelp.MEDIA_SESSION_ACTIONS)
                .setState(state, PlaybackStateCompat.PLAYBACK_POSITION_UNKNOWN, if (state == PlaybackStateCompat.STATE_PLAYING) 1f else 0f)
                // 为系统媒体控件添加定时按钮
                .addCustomAction(
                    PlaybackStateCompat.CustomAction.Builder(
                        "ACTION_ADD_TIMER",
                        getString(R.string.set_timer),
                        R.drawable.ic_time_add_24dp
                    ).build()
                )
                .build()
        )
    }

    /**
     * 初始化MediaSession, 注册多媒体按钮
     */
    @SuppressLint("UnspecifiedImmutableFlag")
    private fun initMediaSession() {
        mediaSessionCompat.setCallback(object : MediaSessionCompat.Callback() {
            override fun onPlay() {
                if (pause) resumeReadAloud()
            }

            override fun onPause() {
                pauseReadAloud()
            }

            override fun onSkipToNext() = skip(KeyEvent.KEYCODE_MEDIA_NEXT)
            override fun onSkipToPrevious() = skip(KeyEvent.KEYCODE_MEDIA_PREVIOUS)

            private fun skip(code: Int) {
                when (mediaKey(KeyEvent.ACTION_DOWN, code, getPrefBoolean(PreferKey.mediaButtonPerNext))) {
                    MediaCommand.NextChapter -> nextChapter()
                    MediaCommand.PrevChapter -> prevChapter()
                    MediaCommand.NextParagraph -> nextP()
                    MediaCommand.PrevParagraph -> prevP()
                    else -> Unit
                }
            }

            override fun onStop() {
                stopSelf()
            }

            override fun onCustomAction(action: String, extras: Bundle?) {
                if (action == "ACTION_ADD_TIMER") sleepTimer.add(timeMinute)
            }

            override fun onMediaButtonEvent(mediaButtonEvent: Intent): Boolean {
                return MediaButtonReceiver.handleIntent(
                    this@BaseReadAloudService, mediaButtonEvent
                )
            }
        })
        mediaSessionCompat.setMediaButtonReceiver(
            broadcastPendingIntent<MediaButtonReceiver>(Intent.ACTION_MEDIA_BUTTON)
        )
        mediaSessionCompat.isActive = true
    }

    /**
     * 注册多媒体按钮监听
     */
    private fun initBroadcastReceiver() {
        val intentFilter = IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
        registerReceiver(broadcastReceiver, intentFilter)
    }

    /**
     * 音频焦点变化
     */
    override fun onAudioFocusChange(focusChange: Int) {
        when (MediaHelp.onFocusChange(focusChange, pause, needResumeOnAudioFocusGain, speech = true)) {
            AudioManager.AUDIOFOCUS_GAIN -> resumeReadAloud()
            AudioManager.AUDIOFOCUS_LOSS -> pauseReadAloud()
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                needResumeOnAudioFocusGain = true
                pauseReadAloud(false)
            }
        }
    }

    private fun choiceMediaStyle(): androidx.media.app.NotificationCompat.MediaStyle {
        val mediaStyle = androidx.media.app.NotificationCompat.MediaStyle()
            .setShowActionsInCompactView(1, 2, 4)
        if (getPrefBoolean(PreferKey.systemMediaControlCompatibilityChange)) {
            //fix #4090 android 14 can not show play control in lock screen
            mediaStyle.setMediaSession(mediaSessionCompat.sessionToken)
        }
        return mediaStyle
    }

    private fun createNotification(): NotificationCompat.Builder {
        var nTitle: String = when {
            pause -> getString(R.string.read_aloud_pause)
            timeMinute > 0 -> getString(
                R.string.read_aloud_timer,
                timeMinute
            )

            else -> getString(R.string.read_aloud_t)
        }
        nTitle += ": ${ReadBook.book?.name}"
        var nSubtitle = ReadBook.curTextChapter?.title
        if (nSubtitle.isNullOrBlank())
            nSubtitle = getString(R.string.read_aloud_s)
        val builder = NotificationCompat
            .Builder(this, AppConst.channelIdReadAloud)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setCategory(NotificationCompat.CATEGORY_TRANSPORT)
            .setSmallIcon(R.drawable.ic_volume_up)
            .setSubText(getString(R.string.read_aloud))
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentTitle(nTitle)
            .setContentText(nSubtitle)
            .setContentIntent(
                activityPendingIntent<ReadBookActivity>("activity") {
                    putExtra("bookUrl", ReadBook.book?.bookUrl)
                    putExtra("inBookshelf", ReadBook.inBookshelf)
                }
            )
            .setVibrate(null)
            .setSound(null)
            .setLights(0, 0, 0)
        builder.setLargeIcon(cover)
        // 按钮定义：上一章、播放、停止、下一章、定时
        builder.addAction(
            R.drawable.ic_skip_previous,
            getString(R.string.previous_chapter),
            aloudServicePendingIntent(IntentAction.prev)
        )
        if (pause) {
            builder.addAction(
                R.drawable.ic_play_24dp,
                getString(R.string.resume),
                aloudServicePendingIntent(IntentAction.resume)
            )
        } else {
            builder.addAction(
                R.drawable.ic_pause_24dp,
                getString(R.string.pause),
                aloudServicePendingIntent(IntentAction.pause)
            )
        }
        builder.addAction(
            R.drawable.ic_stop_black_24dp,
            getString(R.string.stop),
            aloudServicePendingIntent(IntentAction.stop)
        )
        builder.addAction(
            R.drawable.ic_skip_next,
            getString(R.string.next_chapter),
            aloudServicePendingIntent(IntentAction.next)
        )
        builder.addAction(
            R.drawable.ic_time_add_24dp,
            getString(R.string.set_timer),
            aloudServicePendingIntent(IntentAction.addTimer)
        )
        builder.setStyle(choiceMediaStyle())
        return builder
    }

    /**
     * 更新通知
     */
    override fun startForegroundNotification() = notifications.start(
        getString(R.string.read_aloud_t), ReadBook.book?.name ?: getString(R.string.read_aloud_s)
    )

    abstract fun aloudServicePendingIntent(actionStr: String): PendingIntent?

    open fun prevChapter() {
        toLast = false
        resumeReadAloudInternal()
        ReadBook.moveToPrevChapter(true, toLast = false)
    }

    open fun nextChapter() {
        ReadBook.upReadTime()
        AppLog.putDebug("${ReadBook.curTextChapter?.chapter?.title} 朗读结束跳转下一章并朗读")
        resumeReadAloudInternal()
        if (!ReadBook.moveToNextChapter(true)) {
            stopSelf()
        }
    }

    private fun initPhoneStateListener() {
        val needRegister = AppConfig.ignoreAudioFocus && AppConfig.pauseReadAloudWhilePhoneCalls
        if (needRegister && registeredPhoneStateListener) {
            return
        }
        if (needRegister) {
            registerPhoneStateListener(phoneStateListener)
        } else {
            unregisterPhoneStateListener(phoneStateListener)
        }
    }

    private fun unregisterPhoneStateListener(l: PhoneStateListener) {
        if (registeredPhoneStateListener) {
            withReadPhoneStatePermission {
                telephonyManager.listen(l, PhoneStateListener.LISTEN_NONE)
                registeredPhoneStateListener = false
            }
        }
    }

    private fun registerPhoneStateListener(l: PhoneStateListener) {
        withReadPhoneStatePermission {
            telephonyManager.listen(l, PhoneStateListener.LISTEN_CALL_STATE)
            registeredPhoneStateListener = true
        }
    }

    private fun withReadPhoneStatePermission(block: () -> Unit) {
        try {
            block.invoke()
        } catch (_: SecurityException) {
            PermissionsCompat.Builder()
                .addPermissions(Permissions.READ_PHONE_STATE)
                .rationale(R.string.read_aloud_read_phone_state_permission_rationale)
                .onGranted {
                    try {
                        block.invoke()
                    } catch (_: SecurityException) {
                        LogUtils.d(TAG, "Grant read phone state permission fail.")
                    }
                }
                .request()
        }
    }

    @Suppress("OVERRIDE_DEPRECATION")
    inner class ReadAloudPhoneStateListener : PhoneStateListener() {
        override fun onCallStateChanged(state: Int, phoneNumber: String?) {
            super.onCallStateChanged(state, phoneNumber)
            val change = changeSpeechOnCall(state, pause, needResumeOnCallStateIdle)
            when (state) {
                TelephonyManager.CALL_STATE_IDLE -> {
                    if (change) {
                        AppLog.put("来电结束,继续朗读")
                        resumeReadAloud()
                    } else {
                        AppLog.put("来电结束")
                    }
                }

                TelephonyManager.CALL_STATE_RINGING -> {
                    if (change) {
                        AppLog.put("来电响铃,暂停朗读")
                        pauseReadAloud()
                        needResumeOnCallStateIdle = true
                    } else {
                        AppLog.put("来电响铃")
                    }
                }

                TelephonyManager.CALL_STATE_OFFHOOK -> {
                    AppLog.put("来电接听,不做处理")
                }
            }
        }
    }

}
