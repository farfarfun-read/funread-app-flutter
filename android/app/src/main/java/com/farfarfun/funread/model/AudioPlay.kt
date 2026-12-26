package com.farfarfun.funread.model

import com.farfarfun.funread.appCtx
import com.farfarfun.funread.api.nextAudio
import com.farfarfun.funread.api.nextAudioMode
import com.farfarfun.funread.api.AudioAction
import com.farfarfun.funread.api.audioAction
import com.farfarfun.funread.api.audioNavigation
import com.farfarfun.funread.api.audioMillis
import com.farfarfun.funread.api.readerChapter
import com.farfarfun.funread.api.sameSourceBook
import com.farfarfun.funread.api.sameContentSource
import com.farfarfun.funread.api.AudioBook
import com.farfarfun.funread.api.saveReaderPosition
import com.farfarfun.funread.api.saveAudioDuration
import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.IntentAction
import com.farfarfun.funread.constant.Status
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.book.simulatedTotalChapterNum
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.api.AudioTrack
import com.farfarfun.funread.api.audioSeek
import com.farfarfun.funread.api.playbackMinutes
import com.farfarfun.funread.api.resolveAudioUrl
import com.farfarfun.funread.service.AudioPlayService
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.startForegroundServiceCompat
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.Dispatchers.Main
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import kotlinx.coroutines.CoroutineStart

@SuppressLint("StaticFieldLeak")
@Suppress("unused")
object AudioPlay : CoroutineScope by MainScope() {
    /**
     * 播放模式枚举
     */
    enum class PlayMode(val iconRes: Int) {
        LIST_END_STOP(R.drawable.ic_play_mode_list_end_stop),
        SINGLE_LOOP(R.drawable.ic_play_mode_single_loop),
        RANDOM(R.drawable.ic_play_mode_random),
        LIST_LOOP(R.drawable.ic_play_mode_list_loop)
    }

    var playMode = PlayMode.LIST_END_STOP
    @Volatile var status = Status.STOP
    private var activityContext: Context? = null
    private var serviceContext: Context? = null
    private val context: Context get() = activityContext ?: serviceContext ?: appCtx
    var callback: CallBack? = null
    var book: Book? = null
    var chapterSize = 0
    var simulatedChapterSize = 0
    var durChapterIndex = 0
    var durChapterPos = 0
    var durChapter: BookChapter? = null
    var durPlayUrl = ""
    var durAudioSize = 0
    var inBookshelf = false
    var bookSource: BookSource? = null
    private var loading: Coroutine<*>? = null
    internal var revision = 0L
        private set
    internal var playRequest = 0L
        private set
    internal val loadingTrack get() = loading?.isActive == true

    internal fun cancelLoading() {
        playRequest++
        loading?.cancel()
        loading = null
        upLoading(false)
    }

    private fun send(action: String, owner: Context = context, configure: Intent.() -> Unit = {}) {
        val intent = Intent(owner, AudioPlayService::class.java).setAction(action).apply(configure)
        intent.putExtra("playRequest", playRequest)
        intent.putExtra("track", revision)
        try {
            owner.startForegroundServiceCompat(intent)
        } catch (error: Exception) {
            upLoading(false)
            AppLog.put("启动音频播放服务失败", error, true)
        }
    }
    internal val navigation get() = audioNavigation(durChapterIndex, simulatedChapterSize, durChapterPos, durAudioSize)

    fun changePlayMode() {
        playMode = PlayMode.entries[nextAudioMode(playMode.ordinal)]
        postEvent(EventBus.PLAY_MODE_CHANGED, playMode)
    }

    internal fun open(data: AudioBook, shelved: Boolean, keepPosition: Boolean) {
        val current = book
        val same = current != null && current.sameSourceBook(data.book) &&
            bookSource.sameContentSource(data.source) && durChapterIndex == data.index &&
            durChapter?.url == data.chapter?.url
        val active = same && keepPosition
        inBookshelf = shelved
        if (!active) {
            stop()
            revision++
            status = Status.STOP
            durChapterIndex = data.index
            durChapterPos = data.book.durChapterPos.coerceAtLeast(0)
            durPlayUrl = ""
            durAudioSize = 0
            postEvent(EventBus.AUDIO_STATE, status)
            postEvent(EventBus.AUDIO_BUFFER_PROGRESS, 0)
        }
        if (!active || !loadingTrack) {
            book = data.book
            bookSource = data.source
            durChapter = data.chapter
        }
        chapterSize = data.count
        simulatedChapterSize = data.book.simulatedTotalChapterNum(chapterSize)
        if (!active || durAudioSize == 0) durAudioSize = audioMillis(data.chapter?.end ?: 0L)
        if (!active) durChapterPos = audioSeek(durChapterPos.toLong(), durAudioSize)
        publishChapter()
        if (chapterSize > 0) saveRead()
    }

    fun playButton(state: Int = status) {
        when (val command = audioAction(state, durPlayUrl.isNotEmpty(), navigation)) {
            AudioAction.Pause -> pause(context)
            AudioAction.Resume -> resume(context)
            AudioAction.Resolve -> loadPlayUrl()
            AudioAction.Play, AudioAction.Replay ->
                send(if (command == AudioAction.Replay) IntentAction.playNew else IntentAction.play)
        }
    }

    /**
     * 加载播放URL
     */
    private fun loadPlayUrl() {
        val book = book
        val source = bookSource
        if (book == null || source == null) {
            appCtx.toastOnUi("book or source is null")
            return
        }
        if (loadingTrack || durChapterIndex !in 0 until simulatedChapterSize) return
        val start = durChapterIndex
        val total = simulatedChapterSize
        val request = ++playRequest
        upLoading(true)
        loading = Coroutine.async(this, start = CoroutineStart.LAZY) {
            var index = start
            var chapter = checkNotNull(readerChapter(book.bookUrl, index)) { "目录已变更" }
            while (chapter.isVolume && index + 1 < total) {
                ensureActive()
                chapter = checkNotNull(readerChapter(book.bookUrl, ++index)) { "目录已变更" }
            }
            check(!chapter.isVolume) { "当前分卷没有音频章节" }
            val target = AudioTrack(book, chapter, "")
            withContext(Main) {
                check(playRequest == request && AudioPlay.book === book && bookSource === source)
                if (index != durChapterIndex || chapter.url != durChapter?.url) {
                    revision++
                    durChapterIndex = index
                    durChapterPos = 0
                }
                durChapter = chapter
                durAudioSize = audioMillis(chapter.end ?: 0L)
                publishChapter()
                saveRead()
            }
            target to resolveAudioUrl(book, source, chapter)
        }.onSuccess { (target, content) ->
            if (request != playRequest) return@onSuccess
            if (target.matches(AudioPlay.book, durChapter, durChapterIndex, durPlayUrl) && bookSource === source) {
                durPlayUrl = content
                playButton(Status.STOP)
            } else upLoading(false)
        }.onError {
            if (request == playRequest) {
                AppLog.put("获取资源链接出错\n$it", it, true)
                upLoading(false)
            }
        }.onFinally {
            if (request == playRequest) loading = null
        }
        loading?.start()
    }

    private fun publishChapter() {
        val title = durChapter?.title ?: appCtx.getString(R.string.data_loading)
        postEvent(EventBus.AUDIO_SUB_TITLE, title)
        postEvent(EventBus.AUDIO_SIZE, durAudioSize)
        postEvent(EventBus.AUDIO_PROGRESS, durChapterPos)
    }

    fun pause(context: Context) {
        cancelLoading()
        if (AudioPlayService.isRun) send(IntentAction.pause, context)
    }

    fun resume(context: Context) {
        if (AudioPlayService.isRun) send(IntentAction.resume, context)
    }

    fun stop() {
        cancelLoading()
        if (AudioPlayService.isRun) send(IntentAction.stop)
    }

    fun adjustSpeed(adjust: Float) {
        if (AudioPlayService.isRun && adjust.isFinite()) send(IntentAction.adjustSpeed) {
            putExtra("adjust", adjust)
        }
    }

    fun adjustProgress(position: Int) {
        val millis = audioSeek(position.toLong().coerceAtLeast(0), durAudioSize)
        playPositionChanged(millis)
        postEvent(EventBus.AUDIO_PROGRESS, millis)
        if (AudioPlayService.isRun) send(IntentAction.adjustProgress) {
            putExtra("position", millis)
        }
    }

    fun skipTo(index: Int) {
        if (book == null || index !in 0 until simulatedChapterSize) return
        stopPlay()
        revision++
        durChapterIndex = index
        durChapterPos = 0
        durPlayUrl = ""
        durAudioSize = 0
        durChapter = null
        postEvent(EventBus.AUDIO_BUFFER_PROGRESS, 0)
        publishChapter()
        loadPlayUrl()
    }

    fun prev() = skipTo(durChapterIndex - 1)

    fun next() {
        val mode = playMode
        val index = durChapterIndex
        val count = simulatedChapterSize
        val draw = if (mode == PlayMode.RANDOM && count > 0) (0 until count).random() else 0
        val next = nextAudio(mode.ordinal, index, count, draw)
        if (next < 0) stopPlay() else skipTo(next)
    }

    fun setTimer(minute: Int) {
        val value = playbackMinutes(minute)
        if (AudioPlayService.isRun) {
            send(IntentAction.setTimer) { putExtra("minute", value) }
        } else {
            AudioPlayService.timeMinute = value
            postEvent(EventBus.AUDIO_DS, value)
        }
    }

    fun addTimer() {
        if (AudioPlayService.isRun) send(IntentAction.addTimer)
        else setTimer(com.farfarfun.funread.api.timerMinutes(AudioPlayService.timeMinute, true, true))
    }

    fun stopPlay() {
        cancelLoading()
        if (AudioPlayService.isRun) send(IntentAction.stopPlay)
    }

    fun saveRead() {
        val book = book ?: return
        val index = durChapterIndex
        val key = durChapter?.takeIf { it.bookUrl == book.bookUrl && it.index == index }?.url
        book.saveReaderPosition(index, durChapterPos, key)
    }

    /**
     * 保存章节长度
     */
    fun saveDurChapter(audioSize: Long) {
        val chapter = durChapter ?: return
        if (audioSize < 0 || chapter.bookUrl != book?.bookUrl || chapter.index != durChapterIndex) return
        durAudioSize = audioMillis(audioSize)
        saveAudioDuration(chapter, audioSize)
    }

    fun playPositionChanged(position: Int) {
        if (durChapterPos == position) return
        durChapterPos = position
        saveRead()
    }

    fun upLoading(loading: Boolean) {
        callback?.upLoading(loading)
    }

    fun register(context: Context) {
        activityContext = context
        callback = context as CallBack
        if (loadingTrack) upLoading(true)
    }

    fun unregister(context: Context) {
        if (activityContext === context) {
            activityContext = null
            callback = null
        }
    }

    fun registerService(context: Context) {
        serviceContext = context
    }

    fun unregisterService() {
        serviceContext = null
    }

    interface CallBack {

        fun upLoading(loading: Boolean)

    }

}
