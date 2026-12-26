package com.farfarfun.funread.ui.book.read.config

import android.content.DialogInterface
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.lib.theme.getPrimaryTextColor
import com.farfarfun.funread.model.ReadAloud
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.service.BaseReadAloudService
import com.farfarfun.funread.ui.book.read.ReadBookActivity
import com.farfarfun.funread.utils.ColorUtils
import com.farfarfun.funread.utils.dpToPx
import io.flutter.plugin.common.MethodCall

abstract class ReaderBottomDialog(private val height: Int) : BaseDialogFragment(R.layout.dialog_flutter_content) {
    protected val reader get() = requireActivity() as ReadBookActivity
    protected abstract fun panel(): ReaderPane

    override fun onStart() {
        super.onStart()
        dialog?.window?.run {
            clearFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND)
            setBackgroundDrawableResource(R.color.background)
            decorView.setPadding(0, 0, 0, 0)
            setGravity(Gravity.BOTTOM)
            setLayout(ViewGroup.LayoutParams.MATCH_PARENT, height.dpToPx())
        }
    }

    override fun onDismiss(dialog: DialogInterface) {
        super.onDismiss(dialog)
        reader.bottomDialog--
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (reader.bottomDialog++ > 0) {
            dismiss()
            return
        }
        view.setBackgroundColor(bottomBackground)
        if (childFragmentManager.findFragmentById(R.id.dialog_flutter_content) == null) {
            childFragmentManager.beginTransaction().add(R.id.dialog_flutter_content, panel()).commitNow()
        }
    }

    protected fun updateSpeechRate() {
        ReadAloud.upTtsSpeechRate(reader)
        if (!BaseReadAloudService.pause) {
            ReadAloud.pause(reader)
            ReadAloud.resume(reader)
        }
    }
}

class AutoReadDialog : ReaderBottomDialog(129) {
    override fun panel() = Panel()

    class Panel : ReaderPane("autoRead") {
        private val host get() = requireParentFragment() as AutoReadDialog
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf(
            "speed" to R.string.auto_page_speed, "toc" to R.string.chapter_list,
            "menu" to R.string.main_menu, "stop" to R.string.stop, "setting" to R.string.setting
        )

        override fun settings() = mapOf(
            "speed" to ReadBookConfig.autoReadSpeed.coerceIn(1, 120),
            "bar" to bottomBackground,
            "foreground" to requireContext().getPrimaryTextColor(ColorUtils.isColorLight(bottomBackground)),
            "icons" to mapOf(
                "toc" to R.drawable.ic_toc, "menu" to R.drawable.ic_menu,
                "stop" to R.drawable.ic_auto_page_stop, "setting" to R.drawable.ic_settings
            ).mapValues { requireContext().drawableBytes(it.value) }
        )

        override suspend fun handle(call: MethodCall): Any? {
            val dialog = host
            val reader = dialog.reader
            when (call.method) {
                "speed" -> {
                    ReadBookConfig.autoReadSpeed = (call.arguments as Int).coerceIn(1, 120)
                    reader.findViewById<View>(R.id.read_view)?.invalidate()
                    dialog.updateSpeechRate()
                }
                "menu" -> {
                    reader.showMenuBar()
                    dialog.dismissAllowingStateLoss()
                }
                "setting" -> reader.showPageAnimConfig {
                    reader.upPageAnim()
                    ReadBook.loadContent(false)
                }
                "toc" -> reader.openChapterList()
                "stop" -> {
                    reader.autoPageStop()
                    view?.post { dialog.dismissAllowingStateLoss() }
                }
                else -> error("Unknown auto page action")
            }
            return null
        }
    }

    interface CallBack {
        fun showMenuBar()
        fun openChapterList()
        fun autoPageStop()
    }
}
