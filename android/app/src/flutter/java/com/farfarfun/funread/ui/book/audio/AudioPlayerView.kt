package com.farfarfun.funread.ui.book.audio

import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.Status
import com.farfarfun.funread.constant.Theme
import com.farfarfun.funread.databinding.FlutterAudioPlayBinding
import com.farfarfun.funread.model.AudioPlay
import com.farfarfun.funread.service.AudioPlayService
import com.farfarfun.funread.utils.applyNavigationBarMargin
import com.farfarfun.funread.utils.observeEventSticky
import com.farfarfun.funread.utils.toDurationTime
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import io.flutter.embedding.android.TransparencyMode
import io.flutter.plugin.common.MethodCall
import java.util.Locale

abstract class AudioPlayerView :
    VMBaseActivity<FlutterAudioPlayBinding, AudioPlayViewModel>(toolBarTheme = Theme.Dark), AudioPlay.CallBack {
    override val binding by viewBinding(FlutterAudioPlayBinding::inflate)
    protected abstract fun playButton()
    protected abstract fun openChapters()
    private val values = mutableMapOf<String, Any>()
    private var panel: Player? = null

    protected fun initView() {
        binding.audioPanel.applyNavigationBarMargin()
        panel = supportFragmentManager.findFragmentById(R.id.audio_panel) as? Player ?: Player().also {
            supportFragmentManager.beginTransaction().add(R.id.audio_panel, it).commitNow()
        }
    }

    private fun update(vararg changes: Pair<String, Any>) {
        values.putAll(changes)
        panel?.update(changes.toMap())
    }

    override fun observeLiveBus() {
        observeEventSticky<Int>(EventBus.AUDIO_STATE) {
            AudioPlay.status = it
            update("playing" to (it == Status.PLAY))
        }
        observeEventSticky<AudioPlay.PlayMode>(EventBus.PLAY_MODE_CHANGED) { update("mode" to it.name) }
        observeEventSticky<String>(EventBus.AUDIO_SUB_TITLE) {
            update("title" to it, "prev" to (AudioPlay.durChapterIndex > 0),
                "next" to (AudioPlay.durChapterIndex < AudioPlay.simulatedChapterSize - 1))
        }
        observeEventSticky<Int>(EventBus.AUDIO_SIZE) {
            update("duration" to it, "durationText" to it.toDurationTime())
        }
        observeEventSticky<Int>(EventBus.AUDIO_PROGRESS) {
            update("position" to it, "positionText" to it.toDurationTime())
        }
        observeEventSticky<Int>(EventBus.AUDIO_BUFFER_PROGRESS) { update("buffer" to it) }
        observeEventSticky<Float>(EventBus.AUDIO_SPEED) { update("speed" to String.format(Locale.ROOT, "%.1fX", it)) }
        observeEventSticky<Int>(EventBus.AUDIO_DS) { update("minutes" to it) }
    }

    override fun upLoading(loading: Boolean) {
        runOnUiThread { update("loading" to loading) }
    }

    class Player : ReaderPane("audio") {
        private val host get() = requireActivity() as AudioPlayerView
        private var ready = false
        override fun getTransparencyMode() = TransparencyMode.transparent
        override fun shouldAttachEngineToActivity() = true
        override val labels = mapOf(
            "mode" to R.string.play_mode, "timer" to R.string.set_timer, "minutes" to R.string.timer_m,
            "slower" to R.string.skip_previous, "faster" to R.string.skip_next,
            "prev" to R.string.skip_previous, "next" to R.string.skip_next,
            "play" to R.string.audio_play, "pause" to R.string.pause, "stop" to R.string.stop,
            "chapters" to R.string.chapter_list
        )

        override fun settings(): Map<String, Any> {
            val icons = mapOf("timer" to R.drawable.ic_timer_black_24dp, "slower" to R.drawable.ic_fast_rewind,
                "faster" to R.drawable.ic_fast_forward, "prev" to R.drawable.ic_skip_previous,
                "next" to R.drawable.ic_skip_next, "play" to R.drawable.ic_play_24dp,
                "pause" to R.drawable.ic_pause_24dp, "chapters" to R.drawable.ic_chapter_list) +
                AudioPlay.PlayMode.entries.associate { it.name to it.iconRes }
            ready = true
            return mapOf("icons" to icons.mapValues { host.drawableBytes(it.value) },
                "card" to host.getColor(R.color.background_card),
                "values" to host.values.toMap())
        }

        fun update(changes: Map<String, Any>) {
            if (ready) channel.invokeMethod("update", changes)
        }

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "play", "pause" -> host.playButton()
                "stop" -> AudioPlay.stop()
                "mode" -> AudioPlay.changePlayMode()
                "prev" -> AudioPlay.prev()
                "next" -> AudioPlay.next()
                "seek" -> AudioPlay.adjustProgress(call.arguments as Int)
                "slower" -> AudioPlay.adjustSpeed(-0.1f)
                "faster" -> AudioPlay.adjustSpeed(0.1f)
                "chapters" -> host.openChapters()
                "timer" -> return AudioPlayService.timeMinute
                "minutes" -> AudioPlay.setTimer((call.arguments as Int).coerceIn(0, 180))
                else -> error("Unknown audio action")
            }
            return null
        }
    }
}
