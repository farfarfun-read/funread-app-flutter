package com.farfarfun.funread.model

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
import splitties.init.appCtx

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

    fun pause(context: Context) {
        if (BaseReadAloudService.isRun) {
            val intent = Intent(context, aloudClass)
            intent.action = IntentAction.pause
            context.startForegroundServiceCompat(intent)
        }
    }

    fun resume(context: Context) {
        if (BaseReadAloudService.isRun) {
            val intent = Intent(context, aloudClass)
            intent.action = IntentAction.resume
            context.startForegroundServiceCompat(intent)
        }
    }

    fun stop(context: Context) {
        if (BaseReadAloudService.isRun) {
            val intent = Intent(context, aloudClass)
            intent.action = IntentAction.stop
            context.startForegroundServiceCompat(intent)
        }
    }

    fun prevParagraph(context: Context) {
        if (BaseReadAloudService.isRun) {
            val intent = Intent(context, aloudClass)
            intent.action = IntentAction.prevParagraph
            context.startForegroundServiceCompat(intent)
        }
    }

    fun nextParagraph(context: Context) {
        if (BaseReadAloudService.isRun) {
            val intent = Intent(context, aloudClass)
            intent.action = IntentAction.nextParagraph
            context.startForegroundServiceCompat(intent)
        }
    }

    fun upTtsSpeechRate(context: Context) {
        if (BaseReadAloudService.isRun) {
            val intent = Intent(context, aloudClass)
            intent.action = IntentAction.upTtsSpeechRate
            context.startForegroundServiceCompat(intent)
        }
    }

    fun setTimer(context: Context, minute: Int) {
        if (BaseReadAloudService.isRun) {
            val intent = Intent(context, aloudClass)
            intent.action = IntentAction.setTimer
            intent.putExtra("minute", minute)
            context.startForegroundServiceCompat(intent)
        }
    }

}