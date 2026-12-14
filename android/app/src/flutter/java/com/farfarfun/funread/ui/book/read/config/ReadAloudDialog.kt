package com.farfarfun.funread.ui.book.read.config

import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.dialogs.selector
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.lib.theme.getPrimaryTextColor
import com.farfarfun.funread.model.ReadAloud
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.service.BaseReadAloudService
import com.farfarfun.funread.utils.ColorUtils
import com.farfarfun.funread.utils.observeEvent
import com.farfarfun.funread.utils.toastOnUi
import io.flutter.plugin.common.MethodCall

class ReadAloudDialog : ReaderBottomDialog(228) {
    override fun panel() = Panel()

    class Panel : ReaderPane("readAloud") {
        private val host get() = requireParentFragment() as ReadAloudDialog
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf(
            "prev" to R.string.previous_chapter, "next" to R.string.next_chapter,
            "back" to R.string.prev_sentence, "forward" to R.string.next_sentence,
            "play" to R.string.audio_play, "pause" to R.string.pause, "stop" to R.string.stop,
            "saveTimer" to R.string.set_timer, "timer" to R.string.timer_m,
            "speed" to R.string.read_aloud_speed, "follow" to R.string.flow_sys,
            "reduce" to R.string.tts_speech_reduce, "add" to R.string.tts_speech_add,
            "toc" to R.string.chapter_list, "menu" to R.string.main_menu,
            "background" to R.string.to_backstage, "setting" to R.string.setting
        )

        override fun settings() = mapOf(
            "speed" to AppConfig.ttsSpeechRate, "follow" to AppConfig.ttsFlowSys,
            "paused" to BaseReadAloudService.pause,
            "timer" to (BaseReadAloudService.timeMinute.takeIf { it > 0 } ?: AppConfig.ttsTimer),
            "bar" to bottomBackground,
            "foreground" to requireContext().getPrimaryTextColor(ColorUtils.isColorLight(bottomBackground)),
            "icons" to mapOf(
                "back" to R.drawable.ic_skip_previous, "forward" to R.drawable.ic_skip_next,
                "play" to R.drawable.ic_play_24dp, "pause" to R.drawable.ic_pause_24dp,
                "stop" to R.drawable.ic_stop_black_24dp, "saveTimer" to R.drawable.ic_time_add_24dp,
                "reduce" to R.drawable.ic_reduce, "add" to R.drawable.ic_add,
                "toc" to R.drawable.ic_toc, "menu" to R.drawable.ic_menu,
                "background" to R.drawable.ic_visibility_off, "setting" to R.drawable.ic_settings
            ).mapValues { requireContext().drawableBytes(it.value) }
        )

        override fun onViewCreated(view: android.view.View, savedInstanceState: android.os.Bundle?) {
            super.onViewCreated(view, savedInstanceState)
            observeEvent<Int>(EventBus.ALOUD_STATE) { channel.invokeMethod("paused", BaseReadAloudService.pause) }
            observeEvent<Int>(EventBus.READ_ALOUD_DS) { channel.invokeMethod("timer", it) }
        }

        override suspend fun handle(call: MethodCall): Any? {
            val dialog = host
            val reader = dialog.reader
            when (call.method) {
                "menu" -> {
                    reader.showMenuBar()
                    dialog.dismissAllowingStateLoss()
                }
                "setting" -> ReadAloudConfigDialog().show(dialog.childFragmentManager, "readAloudConfigDialog")
                "prev" -> ReadBook.moveToPrevChapter(upContent = true, toLast = false)
                "next" -> ReadBook.moveToNextChapter(true)
                "stop" -> {
                    ReadAloud.stop(reader)
                    dialog.dismissAllowingStateLoss()
                }
                "play", "pause" -> reader.onClickReadAloud()
                "back" -> ReadAloud.prevParagraph(reader)
                "forward" -> ReadAloud.nextParagraph(reader)
                "toc" -> reader.openChapterList()
                "background" -> reader.finish()
                "follow", "speed", "reduce", "add" -> {
                    when (call.method) {
                        "follow" -> AppConfig.ttsFlowSys = call.arguments as Boolean
                        "speed" -> AppConfig.ttsSpeechRate = (call.arguments as Int).coerceIn(0, 45)
                        "reduce" -> AppConfig.ttsSpeechRate--
                        "add" -> AppConfig.ttsSpeechRate++
                    }
                    dialog.updateSpeechRate()
                }
                "saveTimer" -> {
                    AppConfig.ttsTimer = (call.arguments as Int).coerceIn(0, 180)
                    toastOnUi("保存设定时间成功！")
                }
                "timer" -> ReadAloud.setTimer(reader, (call.arguments as Int).coerceIn(0, 180))
                "presets" -> {
                    val times = intArrayOf(0, 5, 10, 15, 30, 60, 90, 180)
                    reader.selector("设定时间", times.map { "$it 分钟" }) { _, index ->
                        ReadAloud.setTimer(reader, times[index])
                    }
                }
                else -> error("Unknown read aloud action")
            }
            return null
        }
    }

    interface CallBack {
        fun showMenuBar()
        fun openChapterList()
        fun onClickReadAloud()
        fun finish()
    }
}
