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
import com.farfarfun.funread.utils.dpToPx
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
    protected abstract val limits: IntArray
    protected abstract fun initial(): Pair<String, Any>
    protected abstract fun change(call: MethodCall)
    override fun panel() = Panel()

    override fun onStart() {
        super.onStart()
        dialog?.window?.clearFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND)
        resize(66 + 44 * limits.size)
    }

    class Panel : ReaderPane("mangaFilter") {
        private val host get() = requireParentFragment() as MangaFilterDialog
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf(
            "color" to R.string.manga_color_filter, "brightness" to R.string.brightness,
            "epaper" to R.string.manga_epaper_stting, "threshold" to R.string.manga_epaper_value,
            "minus" to R.string.reduce, "plus" to R.string.plus
        )

        override fun settings() = mapOf(
            host.initial(), "limits" to host.limits,
            "minus" to requireContext().drawableBytes(R.drawable.ic_reduce),
            "plus" to requireContext().drawableBytes(R.drawable.ic_add)
        )

        override suspend fun handle(call: MethodCall): Any? {
            if (call.method == "height") host.resize(call.arguments as Int) else host.change(call)
            return null
        }
    }
}

class MangaEpaperDialog : MangaFilterDialog() {
    // v1.3.1 displays the saved setting but commits 150 if the user never adjusts it.
    private var threshold = 150
    override val limits get() = ReaderSliders.epaper
    override fun initial() = "values" to listOf(AppConfig.mangaEInkThreshold)

    override fun change(call: MethodCall) {
        require(call.method == "edge" && call.argument<Int>("index") == 0)
        val value = requireNotNull(call.argument<Int>("value")).coerceIn(0, limits.single())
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
    private var draft = AppConfig.mangaColorFilter
    override val limits get() = ReaderSliders.manga
    override fun initial() = "saved" to draft

    override fun change(call: MethodCall) {
        when (call.method) {
            "draft" -> draft = call.arguments as String
            "preview" -> {
                val brightness = requireNotNull(call.argument<Int>("brightness")).coerceIn(0, limits.first())
                draft = requireNotNull(call.argument<String>("color"))
                (activity as? Callback)?.updateColorFilter(draft, brightness)
            }
            else -> error("Unknown manga filter action")
        }
    }

    override fun onDismiss(dialog: DialogInterface) {
        super.onDismiss(dialog)
        AppConfig.mangaColorFilter = draft
    }

    interface Callback {
        fun updateColorFilter(config: String, brightness: Int)
    }
}
