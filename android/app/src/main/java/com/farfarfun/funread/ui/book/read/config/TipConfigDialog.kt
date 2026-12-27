package com.farfarfun.funread.ui.book.read.config

import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import com.farfarfun.funread.R
import com.farfarfun.funread.api.ReaderSliders
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.observeEvent
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.windowSize
import io.flutter.plugin.common.MethodCall

class TipConfigDialog : BaseDialogFragment(R.layout.dialog_flutter_content) {
    companion object {
        const val TIP_COLOR = 7897
        const val TIP_DIVIDER_COLOR = 7898
    }

    override fun onStart() {
        super.onStart()
        resize(680.dpToPx())
    }

    private fun resize(height: Int) {
        val available = requireActivity().windowManager.windowSize.heightPixels
        setLayout(ViewGroup.LayoutParams.MATCH_PARENT, height.coerceAtMost(available))
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (ReadBookConfig.config.titleMode !in 0..2) ReadBookConfig.config.titleMode = 0
        if (childFragmentManager.findFragmentById(R.id.dialog_flutter_content) == null) {
            childFragmentManager.beginTransaction().add(R.id.dialog_flutter_content, Panel()).commitNow()
        }
    }

    class Panel : ReaderPane("tips") {
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf(
            "title" to R.string.body_title, "start" to R.string.title_left,
            "center" to R.string.title_center, "hide" to R.string.title_hide,
            "size" to R.string.title_font_size, "top" to R.string.title_margin_top,
            "bottom" to R.string.title_margin_bottom, "minus" to R.string.reduce,
            "plus" to R.string.plus, "header" to R.string.header, "footer" to R.string.footer,
            "visibility" to R.string.show_hide, "left" to R.string.left,
            "middle" to R.string.middle, "right" to R.string.right,
            "both" to R.string.header_footer, "color" to R.string.text_color,
            "dividerColor" to R.string.tip_divider_color
        )
        override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
            super.onViewCreated(view, savedInstanceState)
            observeEvent<String>(EventBus.TIP_COLOR) { channel.invokeMethod("choices", choices()) }
        }

        private fun choices() = with(ReadBookConfig.config) {
            mapOf("header" to headerMode, "footer" to footerMode, "slots" to ReaderSliders.slotValues(),
                "color" to tipColor, "dividerColor" to tipDividerColor)
        }

        override fun settings() = mapOf(
            "mode" to ReadBookConfig.config.titleMode, "values" to ReaderSliders.titleValues(),
            "limits" to ReaderSliders.tips,
            "minus" to requireContext().drawableBytes(R.drawable.ic_reduce),
            "plus" to requireContext().drawableBytes(R.drawable.ic_add),
            "choices" to choices(),
            "options" to mapOf(
                "header" to listOf(getString(R.string.hide_when_status_bar_show), getString(R.string.show), getString(R.string.hide)),
                "footer" to listOf(getString(R.string.show), getString(R.string.hide)),
                "slots" to resources.getStringArray(R.array.read_tip).toList(),
                "color" to resources.getStringArray(R.array.tip_color).toList(),
                "dividerColor" to resources.getStringArray(R.array.tip_divider_color).toList()
            )
        )

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "height" -> {
                    val host = requireParentFragment() as TipConfigDialog
                    val decor = host.dialog?.window?.decorView ?: return null
                    host.resize((call.arguments as Int).dpToPx() + decor.paddingTop + decor.paddingBottom)
                }
                "mode" -> {
                    ReadBookConfig.config.titleMode = (call.arguments as Int).also { require(it in 0..2) }
                    postEvent(EventBus.UP_CONFIG, arrayListOf(5))
                }
                "edge" -> {
                    val i = requireNotNull(call.argument<Int>("index"))
                    ReaderSliders.setTitle(i, requireNotNull(call.argument<Int>("value")))
                    postEvent(EventBus.UP_CONFIG, arrayListOf(8, 5))
                }
                "select" -> {
                    val field = call.argument<String>("field")
                    val i = requireNotNull(call.argument<Int>("index"))
                    with(ReadBookConfig.config) {
                        when (field) {
                            "header" -> headerMode = i.also { require(it in 0..2) }
                            "footer" -> footerMode = i.also { require(it in 0..1) }
                            "slots" -> ReaderSliders.setSlot(requireNotNull(call.argument<Int>("slot")), i)
                            "color", "dividerColor" -> {
                                val text = field == "color"
                                val custom = if (text) 1 else 2
                                require(i in 0..custom)
                                if (i == custom) {
                                    requireActivity().chooseReaderColor(
                                        if (text) TIP_COLOR else TIP_DIVIDER_COLOR, android.graphics.Color.BLACK
                                    )
                                    return null
                                }
                                if (text) tipColor = 0 else tipDividerColor = i - 1
                            }
                            else -> error("Unknown header or footer field")
                        }
                    }
                    postEvent(EventBus.UP_CONFIG, if (field == "slots") arrayListOf(2, 6) else arrayListOf(2))
                    return choices()
                }
                else -> error("Unknown reader layout action")
            }
            return null
        }
    }
}
