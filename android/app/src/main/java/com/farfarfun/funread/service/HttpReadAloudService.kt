package com.farfarfun.funread.service

import android.annotation.SuppressLint
import android.app.PendingIntent
import android.net.Uri
import androidx.core.net.toUri
import androidx.lifecycle.lifecycleScope
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.Timeline
import androidx.media3.database.StandaloneDatabaseProvider
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.cache.CacheDataSink
import androidx.media3.datasource.cache.CacheDataSource
import androidx.media3.datasource.cache.LeastRecentlyUsedCacheEvictor
import androidx.media3.datasource.cache.SimpleCache
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.offline.DefaultDownloaderFactory
import androidx.media3.exoplayer.offline.DownloadRequest
import androidx.media3.exoplayer.offline.Downloader
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.source.MediaSource
import androidx.media3.exoplayer.upstream.DefaultLoadErrorHandlingPolicy
import androidx.media3.exoplayer.upstream.LoadErrorHandlingPolicy
import com.farfarfun.funread.R
import com.farfarfun.funread.api.SpeechAudio
import com.farfarfun.funread.api.SpeechDownloads
import com.farfarfun.funread.api.SpeechMove
import com.farfarfun.funread.api.SpeechRecovery
import com.farfarfun.funread.api.speechCrossing
import com.farfarfun.funread.api.speechElapsed
import com.farfarfun.funread.api.speechFailure
import com.farfarfun.funread.api.speechParts
import com.farfarfun.funread.api.speechQueue
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.help.exoplayer.InputStreamDataSource
import com.farfarfun.funread.help.http.okHttpClient
import com.farfarfun.funread.model.ReadAloud
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.book.read.page.entities.TextChapter
import com.farfarfun.funread.utils.servicePendingIntent
import com.farfarfun.funread.utils.toastOnUi
import java.io.File
import java.io.IOException
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Dispatchers.Main
import kotlinx.coroutines.FlowPreview
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.debounce
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.runInterruptible
import kotlinx.coroutines.withContext
import splitties.init.appCtx

/**
 * 在线朗读
 */
@SuppressLint("UnsafeOptInUsageError")
class HttpReadAloudService : BaseReadAloudService(),
    Player.Listener {
    private val exoPlayer: ExoPlayer by lazy {
        ExoPlayer.Builder(this).setLoadControl(
            DefaultLoadControl.Builder().setBufferDurationsMs(
                1800_000_000,
                1800_000_000,
                DefaultLoadControl.DEFAULT_BUFFER_FOR_PLAYBACK_MS,
                DefaultLoadControl.DEFAULT_BUFFER_FOR_PLAYBACK_AFTER_REBUFFER_MS
            ).build()
        ).build()
    }
    private val speechFolder by lazy { File(cacheDir, "httpTTS") }
    private val cache by lazy {
        SimpleCache(
            File(cacheDir, "httpTTS_cache"),
            LeastRecentlyUsedCacheEvictor(128 * 1024 * 1024),
            StandaloneDatabaseProvider(appCtx)
        )
    }
    private val cacheDataSinkFactory by lazy {
        CacheDataSink.Factory()
            .setCache(cache)
    }
    private val loadErrorHandlingPolicy by lazy {
        CustomLoadErrorHandlingPolicy()
    }
    private var batch: Job? = null
    private var playIndexJob: Job? = null
    private var playErrorNo = 0
    private val loadingState = MutableStateFlow(false)

    override fun onCreate() {
        super.onCreate()
        exoPlayer.addListener(this)
    }

    override fun onDestroy() {
        playStop()
        exoPlayer.removeListener(this)
        super.onDestroy()
        exoPlayer.release()
        cache.release()
        val folder = speechFolder
        val title = textChapter?.title
        Coroutine.async { SpeechDownloads.trim(folder, title) }
    }

    override fun play() {
        playStop()
        if (!requestFocus()) return
        if (contentList.isEmpty() || textChapter !== ReadBook.curTextChapter) {
            ReadBook.readAloud()
            return
        }
        super.play()
        enqueueAudio()
    }

    override fun playStop() {
        batch?.cancel()
        batch = null
        playIndexJob?.cancel()
        exoPlayer.stop()
        exoPlayer.clearMediaItems()
    }

    private fun current(job: Job, chapter: TextChapter) = batch === job && job.isActive &&
        textChapter === chapter && ReadBook.curTextChapter === chapter

    private fun enqueueAudio() {
        val chapter = textChapter ?: return
        val engine = ReadAloud.httpTTS ?: return pauseReadAloud()
        val audio = SpeechAudio(engine.copy())
        val downloads = SpeechDownloads(audio, speechFolder) { resources.openRawResource(R.raw.silent_sound) }
        val parts = contentList.speechParts(nowSpeak, paragraphStartPos)
        val split = readAloudByPage
        val stream = AppConfig.streamReadAloudAudio
        // Media3 may open a source after every item has been enqueued. Keep its job until replacement.
        val job = SupervisorJob(lifecycleScope.coroutineContext[Job])
        batch = job
        pageChanged = false
        lifecycleScope.launch(IO + job) {
            try {
                for (text in parts) {
                    ensureActive()
                    val source = if (stream) {
                        val factory = createDataSourceFactory(downloads, text, job, chapter)
                        createMediaSource(factory, downloads.key(text, chapter.title))
                    } else null
                    val item = if (source == null) {
                        MediaItem.fromUri(Uri.fromFile(downloads.file(text, chapter.title)))
                    } else null
                    withContext(Main) {
                        if (!current(job, chapter)) throw CancellationException("已切换朗读章节")
                        if (source != null) exoPlayer.addMediaSource(source)
                        else exoPlayer.addMediaItem(checkNotNull(item))
                    }
                }
            } catch (e: Exception) {
                ensureActive()
                if (e is CancellationException) return@launch
                withContext(Main) { downloadFailed(job, chapter, e) }
                return@launch
            }
            val next = withContext(Main) {
                if (current(job, chapter)) ReadBook.nextTextChapter else null
            } ?: return@launch
            if (!next.isCompleted) return@launch
            try {
                val upcoming = next.getNeedReadAloud(0, split, 0, 1).speechQueue(if (stream) Int.MAX_VALUE else 10)
                // Background misses must not exhaust the current player's retry budget.
                val prefetch = SpeechDownloads(audio, speechFolder) { resources.openRawResource(R.raw.silent_sound) }
                for (text in upcoming) {
                    ensureActive()
                    if (!stream) prefetch.file(text, next.title)
                    else prefetchStream(prefetch, text, job, next.title)
                }
            } catch (e: Exception) {
                ensureActive()
                if (e !is CancellationException) AppLog.put("朗读预下载出错\n${e.localizedMessage}", e)
            }
        }
    }

    private fun downloadFailed(job: Job, chapter: TextChapter, error: Exception) {
        if (!current(job, chapter)) return
        AppLog.put("朗读下载出错\n${error.localizedMessage}", error, true)
        playStop()
        pauseReadAloud()
    }

    @OptIn(FlowPreview::class)
    private suspend fun prefetchStream(downloads: SpeechDownloads, text: String, job: Job, title: String) {
        loadingState.debounce(1.seconds).first { !it }
        val factory = createDataSourceFactory(downloads, text, job, chapter = null)
        val downloader = createDownloader(factory, downloads.key(text, title))
        runInterruptible { downloader.download(null) }
    }

    private fun createDataSourceFactory(
        downloads: SpeechDownloads,
        text: String,
        job: Job,
        chapter: TextChapter?
    ): CacheDataSource.Factory {
        val upstreamFactory = DataSource.Factory {
            InputStreamDataSource {
                try {
                    runBlocking(job) { downloads.stream(text) }
                } catch (e: Exception) {
                    if (chapter != null && e !is InterruptedException && e !is CancellationException) {
                        lifecycleScope.launch(Main) { downloadFailed(job, chapter, e) }
                    }
                    throw IOException("无法打开朗读音频", e)
                }
            }
        }
        return CacheDataSource.Factory()
            .setCache(cache)
            .setUpstreamDataSourceFactory(upstreamFactory)
            .setCacheWriteDataSinkFactory(cacheDataSinkFactory)
    }

    private fun createDownloader(factory: CacheDataSource.Factory, fileName: String): Downloader {
        val uri = fileName.toUri()
        val request = DownloadRequest.Builder(fileName, uri).build()
        return DefaultDownloaderFactory(factory, okHttpClient.dispatcher.executorService)
            .createDownloader(request)
    }

    private fun createMediaSource(factory: DataSource.Factory, fileName: String): MediaSource {
        return DefaultMediaSourceFactory(this)
            .setDataSourceFactory(factory)
            .setLoadErrorHandlingPolicy(loadErrorHandlingPolicy)
            .createMediaSource(MediaItem.fromUri(fileName))
    }

    override fun pauseReadAloud(abandonFocus: Boolean) {
        super.pauseReadAloud(abandonFocus)
        kotlin.runCatching {
            playIndexJob?.cancel()
            exoPlayer.pause()
        }
    }

    override fun resumeReadAloud() {
        if (!requestFocus()) return
        super.resumeReadAloud()
        if (textChapter !== ReadBook.curTextChapter || contentList.isEmpty()) {
            playStop()
            ReadBook.readAloud()
        } else if (pageChanged || exoPlayer.mediaItemCount == 0) {
            playStop()
            enqueueAudio()
        } else {
            exoPlayer.play()
            upPlayPos()
        }
    }

    private fun upPlayPos() {
        playIndexJob?.cancel()
        val chapter = textChapter ?: return
        val entry = nowSpeak
        val position = readAloudNumber
        val length = (contentList.getOrNull(entry)?.length ?: return) - paragraphStartPos.coerceAtLeast(0)
        playIndexJob = lifecycleScope.launch {
            upTtsProgress(position + 1)
            val duration = exoPlayer.duration
            var cursor = speechElapsed(length, exoPlayer.currentPosition, duration)
            if (cursor < 0) return@launch
            val interval = duration / length
            var earliest = cursor
            while (earliest <= length) {
                val next = chapter.getPage(pageIndex + 1)?.chapterPosition ?: break
                val crossing = speechCrossing(position, earliest, next)
                if (crossing !in earliest..length) break
                delay((crossing - cursor) * interval)
                if (chapter !== ReadBook.curTextChapter || chapter !== textChapter ||
                    entry != nowSpeak || position != readAloudNumber || pause) break
                pageIndex++
                ReadBook.moveToNextPage()
                upTtsProgress(position + crossing)
                if (crossing == length) break
                cursor = crossing
                earliest = crossing + 1
            }
        }
    }

    /**
     * 更新朗读速度
     */
    override fun upSpeechRate(reset: Boolean) {
        playStop()
        if (textChapter === ReadBook.curTextChapter && contentList.isNotEmpty()) enqueueAudio()
    }

    override fun onPlaybackStateChanged(playbackState: Int) {
        super.onPlaybackStateChanged(playbackState)
        if (batch == null || textChapter !== ReadBook.curTextChapter) return
        when (playbackState) {
            Player.STATE_IDLE -> {
                // 空闲
            }

            Player.STATE_BUFFERING -> {
                // 缓冲中
            }

            Player.STATE_READY -> {
                // 准备好
                if (pause) return
                exoPlayer.play()
                upPlayPos()
            }

            Player.STATE_ENDED -> {
                // 结束
                playErrorNo = 0
                moveSpeech(SpeechMove.HTTP_DONE)
                exoPlayer.stop()
                exoPlayer.clearMediaItems()
            }
        }
    }

    override fun onTimelineChanged(timeline: Timeline, reason: Int) {
        when (reason) {
            Player.TIMELINE_CHANGE_REASON_PLAYLIST_CHANGED -> {
                if (!timeline.isEmpty && exoPlayer.playbackState == Player.STATE_IDLE) {
                    exoPlayer.prepare()
                }
            }

            else -> {}
        }
    }

    override fun onIsLoadingChanged(isLoading: Boolean) {
        loadingState.value = isLoading
    }

    override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) {
        if (batch == null || reason == Player.MEDIA_ITEM_TRANSITION_REASON_PLAYLIST_CHANGED) return
        if (reason == Player.MEDIA_ITEM_TRANSITION_REASON_AUTO) {
            playErrorNo = 0
        }
        if (moveSpeech(SpeechMove.HTTP_DONE)) upPlayPos()
    }

    override fun onPlayerError(error: PlaybackException) {
        super.onPlayerError(error)
        if (batch == null || textChapter !== ReadBook.curTextChapter) return
        AppLog.put("朗读错误\n${contentList.getOrNull(nowSpeak).orEmpty()}", error)
        deleteCurrentSpeakFile()
        playErrorNo++
        when (speechFailure(playErrorNo, playback = true, next = exoPlayer.hasNextMediaItem())) {
            SpeechRecovery.NEXT_ITEM -> {
                exoPlayer.seekToNextMediaItem()
                exoPlayer.prepare()
            }
            SpeechRecovery.ADVANCE -> {
                exoPlayer.clearMediaItems()
                moveSpeech(SpeechMove.HTTP_DONE)
            }
            else -> {
                val message = "朗读连续5次错误, 最后一次错误代码(${error.localizedMessage})"
                toastOnUi(message)
                AppLog.put(message, error)
                playStop()
                pauseReadAloud()
            }
        }
    }

    private fun deleteCurrentSpeakFile() {
        val uri = exoPlayer.currentMediaItem?.localConfiguration?.uri ?: return
        if (uri.scheme != "file") return
        val file = File(uri.path ?: return)
        if (file.parentFile == speechFolder) file.delete()
    }

    override fun aloudServicePendingIntent(actionStr: String): PendingIntent? {
        return servicePendingIntent<HttpReadAloudService>(actionStr)
    }

    class CustomLoadErrorHandlingPolicy : DefaultLoadErrorHandlingPolicy(0) {
        override fun getRetryDelayMsFor(loadErrorInfo: LoadErrorHandlingPolicy.LoadErrorInfo): Long {
            return C.TIME_UNSET
        }
    }

}
