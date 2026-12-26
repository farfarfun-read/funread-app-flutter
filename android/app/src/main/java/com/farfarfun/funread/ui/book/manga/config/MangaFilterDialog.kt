package com.farfarfun.funread.ui.book.manga.config

import android.content.DialogInterface
import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import com.farfarfun.funread.R
import com.farfarfun.funread.api.ReaderSliders
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.fromJsonObject
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.windowSize
import io.flutter.plugin.common.MethodCall

abstract class MangaSettingsDialog : BaseDialogFragment(R.layout.dialog_flutter_content) {
    protected abstract fun panel(): ReaderPane

    protected fun resize(height: Int) {
        val decor = dialog?.window?.decorView ?: return
        val total = height.dpToPx() + decor.paddingTop + decor.paddingBottom
        setLayout(ViewGroup.LayoutParams.MATCH_PARENT, total.coerceAtMost(requireActivity().windowManager.windowSize.heightPixels))
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (childFragmentManager.findFragmentById(R.id.dialog_flutter_content) == null) {
            childFragmentManager.beginTransaction().add(R.id.dialog_flutter_content, panel()).commitNow()
        }
    }
}

abstract class MangaFilterDialog : MangaSettingsDialog() {
    protected abstract val values: List<Int>
    protected abstract fun change(index: Int, value: Int)
    override fun panel() = Panel()

    override fun onStart() {
        super.onStart()
        dialog?.window?.clearFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND)
        resize(66 + 44 * values.size)
    }

    class Panel : ReaderPane("mangaFilter") {
        private val host get() = requireParentFragment() as MangaFilterDialog
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf(
            "color" to R.string.manga_color_filter, "brightness" to R.string.brightness,
            "epaper" to R.string.manga_epaper_stting, "threshold" to R.string.manga_epaper_value,
            "minus" to R.string.reduce, "plus" to R.string.plus
        )

        private val limits get() = if (host is MangaEpaperDialog) ReaderSliders.epaper else ReaderSliders.manga

        override fun settings() = mapOf(
            "values" to host.values, "limits" to limits,
            "minus" to requireContext().drawableBytes(R.drawable.ic_reduce),
            "plus" to requireContext().drawableBytes(R.drawable.ic_add)
        )

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "height" -> host.resize(call.arguments as Int)
                "edge" -> {
                    val index = requireNotNull(call.argument<Int>("index"))
                    require(index in limits.indices)
                    host.change(index, requireNotNull(call.argument<Int>("value")).coerceIn(0, limits[index]))
                }
                else -> error("Unknown manga filter action")
            }
            return null
        }
    }
}

class MangaEpaperDialog : MangaFilterDialog() {
    // v1.3.1 displays the saved setting but commits 150 if the user never adjusts it.
    private var threshold = 150
    override val values get() = listOf(AppConfig.mangaEInkThreshold)

    override fun change(index: Int, value: Int) {
        require(index == 0)
        threshold = value
        (activity as? Callback)?.updateEepaper(value)
    }

    override fun onDismiss(dialog: DialogInterface) {
        super.onDismiss(dialog)
        AppConfig.mangaEInkThreshold = threshold
    }

    interface Callback {
        fun updateEepaper(value: Int)
    }
}

class MangaColorFilterDialog : MangaFilterDialog() {
    private val config = GSON.fromJsonObject<MangaColorFilterConfig>(AppConfig.mangaColorFilter).getOrNull()
        ?: MangaColorFilterConfig()
    private val channels = listOf(config::l, config::r, config::g, config::b, config::a)
    override val values get() = channels.map { it.get() }

    override fun change(index: Int, value: Int) {
        channels[index].set(value)
        (activity as? Callback)?.updateColorFilter(config)
    }

    override fun onDismiss(dialog: DialogInterface) {
        super.onDismiss(dialog)
        AppConfig.mangaColorFilter = config.toJson()
    }

    interface Callback {
        fun updateColorFilter(config: MangaColorFilterConfig)
    }
}
