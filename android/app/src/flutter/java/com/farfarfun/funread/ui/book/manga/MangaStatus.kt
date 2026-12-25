package com.farfarfun.funread.ui.book.manga

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Color
import android.util.AttributeSet
import android.view.MotionEvent
import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.core.content.ContextCompat
import androidx.core.content.res.use
import androidx.core.graphics.ColorUtils
import androidx.core.view.isVisible
import androidx.core.view.updateLayoutParams
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.databinding.ActivityMangaBinding
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.model.ReadManga
import com.farfarfun.funread.ui.book.manga.config.MangaFooterConfig
import com.farfarfun.funread.ui.book.read.MangaMenu
import com.farfarfun.funread.utils.dpToPx
import io.flutter.embedding.android.TransparencyMode
import io.flutter.plugin.common.MethodCall
import java.text.DateFormat
import java.util.Date
import com.google.android.material.R as materialR

// A Flutter texture consumes touches even when the footer has no gesture recognizers.
class MangaStatusHost(context: Context, attrs: AttributeSet) : FrameLayout(context, attrs) {
    var blocking = true
    override fun dispatchTouchEvent(event: MotionEvent) = blocking && super.dispatchTouchEvent(event)
}

class MangaStatus : ReaderPane("mangaStatus") {
    companion object {
        fun attach(host: ReadMangaActivity, binding: ActivityMangaBinding): MangaStatus {
            val manager = host.supportFragmentManager
            val id = binding.mangaStatus.id
            return manager.findFragmentById(id) as? MangaStatus ?: MangaStatus().also {
                manager.beginTransaction().add(id, it).commitNow()
            }
        }
    }

    override val restoreSystemBars = false
    override fun shouldAttachEngineToActivity() = false
    override fun getTransparencyMode() = TransparencyMode.transparent
    override val labels = mapOf("loading" to R.string.loading)
    var loading = true
        private set
    private var message: String? = null
    private var retry = false
    private var label = ""
    private var center = false
    private var hidden = true
    private var revision = 0
    private val clock = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (!loading && !hidden) publish()
        }
    }

    override fun onStart() {
        super.onStart()
        ContextCompat.registerReceiver(requireContext(), clock, IntentFilter(Intent.ACTION_TIME_TICK),
            ContextCompat.RECEIVER_EXPORTED)
        render()
    }

    override fun onStop() {
        requireContext().unregisterReceiver(clock)
        super.onStop()
    }

    private fun snapshot() = mapOf(
        "revision" to revision, "loading" to loading, "message" to message, "retry" to retry,
        "label" to label, "center" to center, "hidden" to hidden,
        "clock" to DateFormat.getTimeInstance(DateFormat.SHORT).format(Date())
    )

    override fun settings(): Map<String, Any> {
        val context = requireContext()
        fun color(attr: Int, fallback: Int) = context.obtainStyledAttributes(intArrayOf(attr)).use {
            ColorUtils.setAlphaComponent(it.getColor(0, fallback), 200)
        }
        return mapOf(
            "background" to context.getColor(R.color.background), "ink" to AppConfig.isEInkMode,
            "foreground" to color(materialR.attr.colorOnSurface, Color.BLACK),
            "outline" to color(materialR.attr.colorSurface, Color.WHITE),
            "state" to snapshot()
        )
    }

    fun showLoading() {
        loading = true
        message = null
        retry = false
        render()
    }

    fun failed(text: String, canRetry: Boolean) {
        if (!loading) return
        message = text
        retry = canRetry
        publish()
    }

    fun loaded() {
        loading = false
        message = null
        retry = false
        render()
    }

    fun footer(config: MangaFooterConfig, text: String) {
        label = text
        center = config.footerOrientation == MangaFooterConfig.ALIGN_CENTER
        hidden = config.hideFooter
        if (!loading) render()
    }

    private fun render() {
        val container = view?.parent as? MangaStatusHost ?: return
        if (container.blocking != loading) {
            container.blocking = loading
            container.updateLayoutParams { height = if (loading) ViewGroup.LayoutParams.MATCH_PARENT else 30.dpToPx() }
            if (loading) container.bringToFront()
            else requireActivity().findViewById<MangaMenu>(R.id.manga_menu)?.bringToFront()
        }
        container.isVisible = loading || !hidden
        publish()
    }

    private fun publish() {
        revision++
        if (view != null) channel.invokeMethod("state", snapshot())
    }

    override suspend fun handle(call: MethodCall) {
        if (call.method == "retry" && retry && call.arguments == revision) {
            showLoading()
            ReadManga.loadOrUpContent()
        }
    }
}
