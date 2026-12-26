package com.farfarfun.funread.model

import com.farfarfun.funread.appCtx
import android.content.Context
import android.content.Intent
import android.os.Bundle
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.IntentAction
import com.farfarfun.funread.api.SpeechEngines
import com.farfarfun.funread.data.entities.HttpTTS
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.service.BaseReadAloudService
import com.farfarfun.funread.service.HttpReadAloudService
import com.farfarfun.funread.service.TTSReadAloudService
import com.farfarfun.funread.utils.LogUtils
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.startForegroundServiceCompat
import com.farfarfun.funread.utils.toastOnUi

object ReadAloud {
    @Volatile private var aloudClass: Class<*> = TTSReadAloudService::class.java
    val ttsEngine get() = ReadBook.book?.readConfig?.ttsEngine ?: AppConfig.ttsEngine
    @Volatile var httpTTS: HttpTTS? = null
        private set

    @Synchronized
    private fun resolveEngine() {
        val http = SpeechEngines.http(ttsEngine)
        httpTTS = http
        aloudClass = if (http == null) TTSReadAloudService::class.java else HttpReadAloudService::class.java
    }

    @Synchronized
    fun upReadAloudClass() {
        stop(appCtx)
        resolveEngine()
    }

    fun play(
        context: Context,
        play: Boolean = true,
        pageIndex: Int = ReadBook.durPageIndex,
        startPos: Int = 0
    ) {
        // Shortcuts can begin reading without going through the reader's play button.
        if (!BaseReadAloudService.isRun) resolveEngine()
        val intent = Intent(context, aloudClass)
        intent.action = IntentAction.play
        intent.putExtra("play", play)
        intent.putExtra("pageIndex", pageIndex)
        intent.putExtra("startPos", startPos)
        LogUtils.d("ReadAloud", intent.toString())
        try {
            context.startForegroundServiceCompat(intent)
        } catch (e: Exception) {
            val msg = "启动朗读服务出错\n${e.localizedMessage}"
            AppLog.put(msg, e)
            context.toastOnUi(msg)
        }
    }

    fun playByEventBus(
        play: Boolean = true,
        pageIndex: Int = ReadBook.durPageIndex,
        startPos: Int = 0
    ) {
        val bundle = Bundle().apply {
            putBoolean("play", play)
            putInt("pageIndex", pageIndex)
            putInt("startPos", startPos)
        }
        postEvent(EventBus.READ_ALOUD_PLAY, bundle)
    }

    private fun control(context: Context, action: String, configure: Intent.() -> Unit = {}) {
        if (!BaseReadAloudService.isRun) return
        try {
            val intent = Intent(context, aloudClass).setAction(action).apply(configure)
            context.startForegroundServiceCompat(intent)
        } catch (error: Exception) {
            AppLog.put("控制朗读服务出错", error, true)
        }
    }

    fun pause(context: Context) = control(context, IntentAction.pause)

    fun resume(context: Context) = control(context, IntentAction.resume)

    fun stop(context: Context) = control(context, IntentAction.stop)

    fun prevChapter(context: Context) = control(context, IntentAction.prev)

    fun nextChapter(context: Context) = control(context, IntentAction.next)

    fun prevParagraph(context: Context) = control(context, IntentAction.prevParagraph)

    fun nextParagraph(context: Context) = control(context, IntentAction.nextParagraph)

    fun upTtsSpeechRate(context: Context) = control(context, IntentAction.upTtsSpeechRate)

    fun setTimer(context: Context, minute: Int) = control(context, IntentAction.setTimer) {
        putExtra("minute", minute)
    }
}
