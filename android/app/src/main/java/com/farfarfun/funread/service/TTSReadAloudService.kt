package com.farfarfun.funread.service

import com.farfarfun.funread.api.speechCrossing
import com.farfarfun.funread.api.SpeechMove

import android.app.PendingIntent
import androidx.lifecycle.lifecycleScope
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.api.silentParagraph
import com.farfarfun.funread.api.speechParts
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.help.MediaHelp
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.api.SpeechEngines
import com.farfarfun.funread.api.SpeechRate
import com.farfarfun.funread.model.ReadAloud
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.utils.LogUtils
import com.farfarfun.funread.utils.servicePendingIntent
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers.Main
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive

/**
 * 本地朗读
 */
class TTSReadAloudService : BaseReadAloudService(), TextToSpeech.OnInitListener {

    private var textToSpeech: TextToSpeech? = null
    private var ttsInitFinish = false
    private val ttsUtteranceListener = TTSUtteranceListener()
    private var speakJob: Coroutine<*>? = null
    private val TAG = "TTSReadAloudService"
    @Volatile private var generation = 0L

    override fun onCreate() {
        super.onCreate()
        kotlin.runCatching {
            initTts()
        }.onFailure {
            AppLog.put("${getString(R.string.tts_init_failed)}\n$it", it, true)
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        clearTTS()
    }

    @Synchronized
    private fun initTts() {
        ttsInitFinish = false
        val engine = SpeechEngines.system(ReadAloud.ttsEngine)?.value
        LogUtils.d(TAG, "initTts engine:$engine")
        textToSpeech = if (engine.isNullOrBlank()) {
            TextToSpeech(this, this)
        } else {
            TextToSpeech(this, this, engine)
        }
        upSpeechRate()
    }

    @Synchronized
    fun clearTTS() {
        textToSpeech?.runCatching {
            stop()
            shutdown()
        }
        textToSpeech = null
        ttsInitFinish = false
    }

    override fun onInit(status: Int) {
        if (status == TextToSpeech.SUCCESS) {
            textToSpeech?.let {
                it.setOnUtteranceProgressListener(ttsUtteranceListener)
                ttsInitFinish = true
                if (!pause && contentList.isNotEmpty()) play()
            }
        } else {
            toastOnUi(R.string.tts_init_failed)
        }
    }

    @Synchronized
    override fun play() {
        if (!ttsInitFinish) return
        if (!requestFocus()) return
        if (contentList.isEmpty()) {
            AppLog.putDebug("朗读列表为空")
            ReadBook.readAloud()
            return
        }
        super.play()
        MediaHelp.playSilentSound(this@TTSReadAloudService)
        speakJob?.cancel()
        val batch = ++generation
        val start = nowSpeak
        val offset = paragraphStartPos
        val content = contentList
        speakJob = execute(start = CoroutineStart.LAZY) {
            LogUtils.d(TAG, "朗读列表大小 ${contentList.size}")
            LogUtils.d(TAG, "朗读页数 ${textChapter?.pageSize}")
            val tts = textToSpeech ?: throw NoStackTraceException("tts is null")
            var isAddedText = false
            for ((part, text) in content.speechParts(start, offset).withIndex()) {
                ensureActive()
                if (batch != generation) return@execute
                val i = start + part
                val utterance = "${AppConst.APP_TAG}$batch:$i"
                if (silentParagraph(text)) {
                    continue
                }
                if (!isAddedText) {
                    val result = tts.runCatching {
                        speak(text, TextToSpeech.QUEUE_FLUSH, null, utterance)
                    }.getOrElse {
                        AppLog.put("tts出错\n${it.localizedMessage}", it, true)
                        TextToSpeech.ERROR
                    }
                    if (result == TextToSpeech.ERROR) {
                        AppLog.put("tts出错 尝试重新初始化")
                        withContext(Main) {
                            if (generation == batch && !pause) {
                                clearTTS()
                                initTts()
                            }
                        }
                        return@execute
                    }
                } else {
                    val result = tts.runCatching {
                        speak(text, TextToSpeech.QUEUE_ADD, null, utterance)
                    }.getOrElse {
                        AppLog.put("tts出错\n${it.localizedMessage}", it, true)
                        TextToSpeech.ERROR
                    }
                    if (result == TextToSpeech.ERROR) {
                        withContext(Main) {
                            if (generation == batch && !pause) {
                                AppLog.put("无法将段落添加到朗读队列", toast = true)
                                pauseReadAloud()
                            }
                        }
                        return@execute
                    }
                }
                isAddedText = true
            }
            LogUtils.d(TAG, "朗读内容添加完成")
            if (!isAddedText) {
                delay(1000)
                withContext(Main) { if (generation == batch && !pause) nextChapter() }
            }
        }.onError {
            AppLog.put("tts朗读出错\n${it.localizedMessage}", it, true)
        }
        speakJob?.start()
    }

    override fun playStop() {
        generation++
        speakJob?.cancel()
        textToSpeech?.runCatching {
            stop()
        }
    }

    /**
     * 更新朗读速度
     */
    override fun upSpeechRate(reset: Boolean) {
        if (AppConfig.ttsFlowSys) {
            if (reset) {
                clearTTS()
                initTts()
            }
        } else {
            val speechRate = SpeechRate.playback / 10f
            textToSpeech?.setSpeechRate(speechRate)
        }
    }

    /**
     * 暂停朗读
     */
    override fun pauseReadAloud(abandonFocus: Boolean) {
        super.pauseReadAloud(abandonFocus)
        playStop()
    }

    /**
     * 恢复朗读
     */
    override fun resumeReadAloud() {
        super.resumeReadAloud()
        if (textChapter === ReadBook.curTextChapter) play() else ReadBook.readAloud()
    }

    /**
     * 朗读监听
     */
    private inner class TTSUtteranceListener : UtteranceProgressListener() {

        private fun current(id: String?, callback: (Int) -> Unit) {
            if (id == null) return
            lifecycleScope.launch(Main.immediate) {
                if (pause || textChapter !== ReadBook.curTextChapter || !id.startsWith("${AppConst.APP_TAG}$generation:")) {
                    return@launch
                }
                val index = id.substringAfterLast(':').toIntOrNull() ?: return@launch
                if (index in contentList.indices) callback(index)
            }
        }

        override fun onStart(s: String) = current(s) { index ->
            val text = contentList.getOrNull(nowSpeak) ?: return@current
            if (silentParagraph(text) && !moveSpeech(SpeechMove.SYSTEM_DONE)) return@current
            if (index == nowSpeak) reportProgress(1, true)
        }

        private fun reportProgress(offset: Int, initial: Boolean) {
            val chapter = textChapter ?: return
            val next = chapter.getPage(pageIndex + 1)?.chapterPosition ?: -1
            val turn = offset >= 0 && speechCrossing(readAloudNumber, offset, next) == offset
            if (turn) {
                pageIndex++
                ReadBook.moveToNextPage()
            }
            if (initial || turn) upTtsProgress(readAloudNumber + offset)
        }

        override fun onDone(s: String) = complete(s)

        private fun complete(id: String?) = current(id) { index ->
            if (index == nowSpeak) moveSpeech(SpeechMove.SYSTEM_DONE)
        }

        override fun onRangeStart(utteranceId: String?, start: Int, end: Int, frame: Int) =
            current(utteranceId) { index -> if (index == nowSpeak) reportProgress(start, false) }

        override fun onError(utteranceId: String?, errorCode: Int) = complete(utteranceId)

        @Deprecated("Deprecated in Java")
        override fun onError(s: String) = complete(s)
    }

    override fun aloudServicePendingIntent(actionStr: String): PendingIntent? {
        return servicePendingIntent<TTSReadAloudService>(actionStr)
    }

}
