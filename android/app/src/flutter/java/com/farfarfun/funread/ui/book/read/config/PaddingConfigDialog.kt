package com.farfarfun.funread.ui.book.read.config

import android.content.DialogInterface
import android.os.Bundle
import android.view.View
import android.view.WindowManager
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.getCompatColor
import com.farfarfun.funread.utils.windowSize
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.setLayout
import io.flutter.plugin.common.MethodCall

class PaddingConfigDialog : BaseDialogFragment(R.layout.dialog_flutter_content) {
    override fun onStart() {
        super.onStart()
        dialog?.window?.clearFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND)
        sizeToContent(700.dpToPx())
    }

    private fun sizeToContent(height: Int) {
        val available = requireActivity().windowManager.windowSize.heightPixels
        setLayout(0.9f, height.coerceAtMost(available))
    }

    override fun onDismiss(dialog: DialogInterface) {
        super.onDismiss(dialog)
        ReadBookConfig.save()
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (childFragmentManager.findFragmentById(R.id.dialog_flutter_content) == null) {
            childFragmentManager.beginTransaction().add(R.id.dialog_flutter_content, Panel()).commitNow()
        }
    }

    class Panel : ReaderPane("padding") {
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf(
            "header" to R.string.header, "body" to R.string.main_body, "footer" to R.string.footer,
            "line" to R.string.showLine, "top" to R.string.padding_top, "bottom" to R.string.padding_bottom,
            "left" to R.string.padding_left, "right" to R.string.padding_right,
            "minus" to R.string.reduce, "plus" to R.string.plus
        )
        private val edges = listOf(
            ReadBookConfig::headerPaddingTop, ReadBookConfig::headerPaddingBottom,
            ReadBookConfig::headerPaddingLeft, ReadBookConfig::headerPaddingRight,
            ReadBookConfig::paddingTop, ReadBookConfig::paddingBottom,
            ReadBookConfig::paddingLeft, ReadBookConfig::paddingRight,
            ReadBookConfig::footerPaddingTop, ReadBookConfig::footerPaddingBottom,
            ReadBookConfig::footerPaddingLeft, ReadBookConfig::footerPaddingRight
        )

        override fun settings() = mapOf(
            "values" to edges.map { it.get() },
            "header" to ReadBookConfig.showHeaderLine, "footer" to ReadBookConfig.showFooterLine,
            "menu" to requireContext().getCompatColor(R.color.background_menu),
            "stroke" to requireContext().getCompatColor(R.color.transparent30),
            "minus" to requireContext().drawableBytes(R.drawable.ic_reduce),
            "plus" to requireContext().drawableBytes(R.drawable.ic_add)
        )

        override suspend fun handle(call: MethodCall): Any? {
            var body = false
            when (call.method) {
                "edge" -> {
                    val i = call.argument<Int>("index")!!
                    edges[i].set(call.argument<Int>("value")!!.coerceIn(0, if (i == 4) 200 else 100))
                    body = i in 4..7
                }
                "header" -> ReadBookConfig.showHeaderLine = call.arguments as Boolean
                "footer" -> ReadBookConfig.showFooterLine = call.arguments as Boolean
                "height" -> {
                    val host = requireParentFragment() as PaddingConfigDialog
                    val decor = host.dialog?.window?.decorView ?: return null
                    host.sizeToContent((call.arguments as Int).dpToPx() + decor.paddingTop + decor.paddingBottom)
                    return null
                }
                else -> error("Unknown padding action")
            }
            postEvent(EventBus.UP_CONFIG, if (body) arrayListOf(10, 5) else arrayListOf(2))
            return null
        }
    }
}
