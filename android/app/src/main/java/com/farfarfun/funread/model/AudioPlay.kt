package com.farfarfun.funread.model

import com.farfarfun.funread.api.nextAudio
import com.farfarfun.funread.api.nextAudioMode
import com.farfarfun.funread.api.AudioAction
import com.farfarfun.funread.api.audioAction
import com.farfarfun.funread.api.audioNavigation
import com.farfarfun.funread.api.audioMillis
import com.farfarfun.funread.help.globalExecutor
import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.IntentAction
import com.farfarfun.funread.constant.Status
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.book.getBookSource
import com.farfarfun.funread.help.book.simulatedTotalChapterNum
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.model.webBook.WebBook
import com.farfarfun.funread.service.AudioPlayService
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.startService
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancelChildren
import splitties.init.appCtx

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
    var status = Status.STOP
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
    private val loadingChapters = java.util.Collections.synchronizedSet(mutableSetOf<Pair<String, Int>>())
    internal val navigation get() = audioNavigation(durChapterIndex, simulatedChapterSize, durChapterPos, durAudioSize)

    fun changePlayMode() {
        playMode = PlayMode.entries[nextAudioMode(playMode.ordinal)]
        postEvent(EventBus.PLAY_MODE_CHANGED, playMode)
    }

    fun upData(book: Book) {
        AudioPlay.book = book
        chapterSize = appDb.bookChapterDao.getChapterCount(book.bookUrl)
        simulatedChapterSize = book.simulatedTotalChapterNum(chapterSize)
        if (durChapterIndex != book.durChapterIndex) {
            stopPlay()
            durChapterIndex = book.durChapterIndex
            durChapterPos = book.durChapterPos
            durPlayUrl = ""
            durAudioSize = 0
        }
        upDurChapter()
    }

    fun resetData(book: Book, source: BookSource? = book.getBookSource()) {
        stop()
        AudioPlay.book = book
        chapterSize = appDb.bookChapterDao.getChapterCount(book.bookUrl)
        simulatedChapterSize = book.simulatedTotalChapterNum(chapterSize)
        bookSource = source
        durChapterIndex = book.durChapterIndex
        durChapterPos = book.durChapterPos
        durPlayUrl = ""
        durAudioSize = 0
        upDurChapter()
        upLoading(false)
        postEvent(EventBus.AUDIO_BUFFER_PROGRESS, 0)
    }

    fun playButton(state: Int = status) {
        when (val command = audioAction(state, durPlayUrl.isNotEmpty(), navigation)) {
            AudioAction.Pause -> pause(context)
            AudioAction.Resume -> resume(context)
            AudioAction.Resolve -> loadPlayUrl()
            AudioAction.Play, AudioAction.Replay -> context.startService<AudioPlayService> {
                action = if (command == AudioAction.Replay) IntentAction.playNew else IntentAction.play
            }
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
        val index = durChapterIndex
        val key = book.bookUrl to index
        fun current() = AudioPlay.book?.bookUrl == key.first && durChapterIndex == index
        if (!loadingChapters.add(key)) return
        var started = false
        try {
            upDurChapter()
            val chapter = durChapter ?: return
            if (!current() || chapter.bookUrl != key.first || chapter.index != index) return
            if (chapter.isVolume) {
                skipTo(index + 1)
                return
            }
            upLoading(true)
            WebBook.getContent(this, source, book, chapter)
                .onSuccess { content ->
                    if (!current()) return@onSuccess
                    if (content.isEmpty()) {
                        upLoading(false)
                        appCtx.toastOnUi("未获取到资源链接")
                    } else {
                        durPlayUrl = content
                        playButton(Status.STOP)
                    }
                }.onError {
                    if (current()) {
                        AppLog.put("获取资源链接出错\n$it", it, true)
                        upLoading(false)
                    }
                }.onCancel {
                    if (current()) upLoading(false)
                }.invokeOnCompletion {
                    loadingChapters.remove(key)
                }
            started = true
        } finally {
            if (!started) loadingChapters.remove(key)
        }
    }

    /**
     * 更新当前章节
     */
    fun upDurChapter() {
        val book = book ?: return
        val index = durChapterIndex
        val chapter = appDb.bookChapterDao.getChapter(book.bookUrl, index)
        if (AudioPlay.book?.bookUrl != book.bookUrl || durChapterIndex != index) return
        durChapter = chapter
        durAudioSize = audioMillis(chapter?.end ?: 0L)
        val title = durChapter?.title ?: appCtx.getString(R.string.data_loading)
        postEvent(EventBus.AUDIO_SUB_TITLE, title)
        postEvent(EventBus.AUDIO_SIZE, durAudioSize)
        postEvent(EventBus.AUDIO_PROGRESS, durChapterPos)
    }

    fun pause(context: Context) {
        if (AudioPlayService.isRun) {
            context.startService<AudioPlayService> {
                action = IntentAction.pause
            }
        }
    }

    fun resume(context: Context) {
        if (AudioPlayService.isRun) {
            context.startService<AudioPlayService> {
                action = IntentAction.resume
            }
        }
    }

    fun stop() {
        if (AudioPlayService.isRun) {
            context.startService<AudioPlayService> {
                action = IntentAction.stop
            }
        }
    }

    fun adjustSpeed(adjust: Float) {
        if (AudioPlayService.isRun) {
            context.startService<AudioPlayService> {
                action = IntentAction.adjustSpeed
                putExtra("adjust", adjust)
            }
        }
    }

    fun adjustProgress(position: Int) {
        durChapterPos = position
        saveRead()
        if (AudioPlayService.isRun) {
            context.startService<AudioPlayService> {
                action = IntentAction.adjustProgress
                putExtra("position", position)
            }
        }
    }

    fun skipTo(index: Int) {
        val url = book?.bookUrl ?: return
        Coroutine.async {
            if (book?.bookUrl != url) return@async
            stopPlay()
            changeChapter(index)
        }
    }

    fun prev() = skipTo(durChapterIndex - 1)

    fun next() {
        stopPlay()
        val mode = playMode
        val index = durChapterIndex
        val count = simulatedChapterSize
        val draw = if (mode == PlayMode.RANDOM && count > 0) (0 until count).random() else 0
        changeChapter(nextAudio(mode.ordinal, index, count, draw))
    }

    private fun changeChapter(target: Int) {
        if (target !in 0 until simulatedChapterSize) return
        durChapterIndex = target
        durChapterPos = 0
        durPlayUrl = ""
        saveRead()
        loadPlayUrl()
    }

    fun setTimer(minute: Int) {
        if (AudioPlayService.isRun) {
            val intent = Intent(context, AudioPlayService::class.java)
            intent.action = IntentAction.setTimer
            intent.putExtra("minute", minute)
            context.startService(intent)
        } else {
            AudioPlayService.timeMinute = minute
            postEvent(EventBus.AUDIO_DS, minute)
        }
    }

    fun addTimer() {
        val intent = Intent(context, AudioPlayService::class.java)
        intent.action = IntentAction.addTimer
        context.startService(intent)
    }

    fun stopPlay() {
        if (AudioPlayService.isRun) {
            context.startService<AudioPlayService> {
                action = IntentAction.stopPlay
            }
        }
    }

    fun saveRead() {
        val book = book ?: return
        val index = durChapterIndex
        val position = durChapterPos
        val time = System.currentTimeMillis()
        val url = book.bookUrl
        val changed = book.durChapterIndex != index
        book.lastCheckCount = 0
        book.durChapterTime = time
        book.durChapterIndex = index
        book.durChapterPos = position
        globalExecutor.execute {
            runCatching {
                val title = if (changed) {
                    appDb.bookChapterDao.getChapter(url, index)?.getDisplayTitle(
                        ContentProcessor.get(book.name, book.origin).getTitleReplaceRules(),
                        book.getUseReplaceRule()
                    )
                } else null
                if (title != null && book.durChapterIndex == index) book.durChapterTitle = title
                appDb.bookDao.saveAudioProgress(url, time, index, position, title)
            }.onFailure { AppLog.put("保存音频进度失败", it) }
        }
    }

    /**
     * 保存章节长度
     */
    fun saveDurChapter(audioSize: Long) {
        val chapter = durChapter ?: return
        if (audioSize < 0 || chapter.bookUrl != book?.bookUrl || chapter.index != durChapterIndex) return
        durAudioSize = audioMillis(audioSize)
        Coroutine.async {
            chapter.end = audioSize
            appDb.bookChapterDao.update(chapter)
        }
    }

    fun playPositionChanged(position: Int) {
        durChapterPos = position
        saveRead()
    }

    fun upLoading(loading: Boolean) {
        callback?.upLoading(loading)
    }

    fun register(context: Context) {
        activityContext = context
        callback = context as CallBack
    }

    fun unregister(context: Context) {
        if (activityContext === context) {
            activityContext = null
            callback = null
        }
        coroutineContext.cancelChildren()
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
