package com.farfarfun.funread.ui.book.audio

import android.graphics.Bitmap
import androidx.core.graphics.drawable.toBitmap
import androidx.lifecycle.lifecycleScope
import com.bumptech.glide.Glide
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.BookCover
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.util.concurrent.ExecutionException
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.base.defaultCoverBytes
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.constant.Status
import com.farfarfun.funread.constant.Theme
import com.farfarfun.funread.databinding.FlutterAudioPlayBinding
import com.farfarfun.funread.model.AudioPlay
import com.farfarfun.funread.service.AudioPlayService
import com.farfarfun.funread.utils.observeEventSticky
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import io.flutter.plugin.common.MethodCall

abstract class AudioPlayerView :
    VMBaseActivity<FlutterAudioPlayBinding, AudioPlayViewModel>(toolBarTheme = Theme.Dark), AudioPlay.CallBack {
    override val binding by viewBinding(FlutterAudioPlayBinding::inflate)
    protected abstract fun playButton()
    protected abstract fun openChapters()
    private val values = mutableMapOf<String, Any?>()
    private var panel: Player? = null

    protected abstract fun audioAction(action: String)

    protected fun upBookTitle(title: String) = update("book" to title)

    private var coverJob: Job? = null

    protected fun upCover(path: String?) {
        coverJob?.cancel()
        update("cover" to null)
        if (path.isNullOrEmpty() || AppConfig.useDefaultCover) return
        val origin = AudioPlay.bookSource?.bookSourceUrl
        val context = applicationContext
        val metrics = resources.displayMetrics
        coverJob = lifecycleScope.launch {
            val bytes = withContext(IO) {
                val size = (260 * metrics.density).toInt()
                val target = BookCover.load(context, path, sourceOrigin = origin)
                    .fitCenter().disallowHardwareConfig().submit(size, size * 2)
                try {
                    val image = try {
                        target.get()
                    } catch (_: ExecutionException) {
                        return@withContext null
                    }
                    val output = ByteArrayOutputStream()
                    image.toBitmap().compress(Bitmap.CompressFormat.PNG, 100, output)
                    output.toByteArray()
                } finally {
                    Glide.with(context).clear(target)
                }
            }
            update("cover" to bytes)
        }
    }

    protected fun initView() {
        panel = supportFragmentManager.findFragmentById(R.id.audio_panel) as? Player ?: Player().also {
            supportFragmentManager.beginTransaction().add(R.id.audio_panel, it).commitNow()
        }
    }

    private fun update(vararg changes: Pair<String, Any?>) {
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
            val navigation = AudioPlay.navigation
            update("title" to it, "prev" to (navigation and 1 != 0), "next" to (navigation and 2 != 0))
        }
        observeEventSticky<Int>(EventBus.AUDIO_SIZE) {
            update("duration" to it)
        }
        observeEventSticky<Int>(EventBus.AUDIO_PROGRESS) {
            update("position" to it)
        }
        observeEventSticky<Int>(EventBus.AUDIO_BUFFER_PROGRESS) { update("buffer" to it) }
        observeEventSticky<Float>(EventBus.AUDIO_SPEED) { update("speed" to it.toDouble()) }
        observeEventSticky<Int>(EventBus.AUDIO_DS) { update("minutes" to it) }
    }

    override fun upLoading(loading: Boolean) {
        runOnUiThread { update("loading" to loading) }
    }

    class Player : ReaderPane("audio") {
        private val host get() = requireActivity() as AudioPlayerView
        private var ready = false
        override fun shouldAttachEngineToActivity() = true
        override val labels = mapOf(
            "mode" to R.string.play_mode, "timer" to R.string.set_timer, "minutes" to R.string.timer_m,
            "slower" to R.string.skip_previous, "faster" to R.string.skip_next,
            "prev" to R.string.skip_previous, "next" to R.string.skip_next,
            "play" to R.string.audio_play, "pause" to R.string.pause, "stop" to R.string.stop,
            "chapters" to R.string.chapter_list, "cover" to R.string.img_cover,
            "changeSource" to R.string.change_origin, "more" to R.string.more_menu,
            "login" to R.string.login, "copyUrl" to R.string.copy_play_url,
            "editSource" to R.string.edit_book_source, "wakeLock" to R.string.audio_play_wake_lock,
            "log" to R.string.log
        )

        override fun settings(): Map<String, Any> {
            val icons = mapOf("changeSource" to R.drawable.ic_exchange, "timer" to R.drawable.ic_timer_black_24dp, "slower" to R.drawable.ic_fast_rewind,
                "faster" to R.drawable.ic_fast_forward, "prev" to R.drawable.ic_skip_previous,
                "next" to R.drawable.ic_skip_next, "play" to R.drawable.ic_play_24dp,
                "pause" to R.drawable.ic_pause_24dp, "chapters" to R.drawable.ic_chapter_list) +
                AudioPlay.PlayMode.entries.associate { it.name to it.iconRes }
            ready = true
            return mapOf("icons" to icons.mapValues { host.drawableBytes(it.value) },
                "card" to host.getColor(R.color.background_card),
                "values" to host.values.toMap())
        }

        fun update(changes: Map<String, Any?>) {
            if (ready) channel.invokeMethod("update", changes)
        }

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "artwork" -> return requireContext().defaultCoverBytes(260)
                "back" -> host.finish()
                "menu" -> return mapOf("login" to !AudioPlay.bookSource?.loginUrl.isNullOrBlank(),
                    "wakeLock" to AppConfig.audioPlayUseWakeLock)
                "changeSource", "login", "copyUrl", "editSource", "wakeLock", "log" -> host.audioAction(call.method)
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
