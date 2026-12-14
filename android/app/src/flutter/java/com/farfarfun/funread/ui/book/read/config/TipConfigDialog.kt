package com.farfarfun.funread.ui.book.read.config

import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import com.farfarfun.funread.R
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.help.config.ReadTipConfig
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.hexString
import com.farfarfun.funread.utils.observeEvent
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.windowSize
import com.jaredrummler.android.colorpicker.ColorPickerDialog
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
        if (ReadBookConfig.titleMode !in 0..2) ReadBookConfig.titleMode = 0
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
        private val sizes = listOf(
            ReadBookConfig::titleSize, ReadBookConfig::titleTopSpacing, ReadBookConfig::titleBottomSpacing
        )
        private val slots = listOf(
            ReadTipConfig::tipHeaderLeft, ReadTipConfig::tipHeaderMiddle, ReadTipConfig::tipHeaderRight,
            ReadTipConfig::tipFooterLeft, ReadTipConfig::tipFooterMiddle, ReadTipConfig::tipFooterRight
        )

        override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
            super.onViewCreated(view, savedInstanceState)
            observeEvent<String>(EventBus.TIP_COLOR) { channel.invokeMethod("choices", choices()) }
        }

        private fun choices() = with(ReadTipConfig) {
            mapOf(
                "header" to getHeaderModes(requireContext())[headerMode].orEmpty(),
                "footer" to getFooterModes(requireContext())[footerMode].orEmpty(),
                "slots" to slots.map { tipNames.getOrElse(tipValues.indexOf(it.get())) { tipNames[none] } },
                "color" to if (tipColor == 0) tipColorNames.first() else "#${tipColor.hexString}",
                "dividerColor" to when (tipDividerColor) {
                    -1, 0 -> tipDividerColorNames[tipDividerColor + 1]
                    else -> "#${tipDividerColor.hexString}"
                }
            )
        }

        override fun settings() = with(ReadTipConfig) {
            mapOf(
                "mode" to ReadBookConfig.titleMode, "values" to sizes.map { it.get() },
                "minus" to requireContext().drawableBytes(R.drawable.ic_reduce),
                "plus" to requireContext().drawableBytes(R.drawable.ic_add),
                "choices" to choices(),
                "options" to mapOf(
                    "header" to getHeaderModes(requireContext()).values.toList(),
                    "footer" to getFooterModes(requireContext()).values.toList(),
                    "slots" to tipNames, "color" to tipColorNames, "dividerColor" to tipDividerColorNames
                )
            )
        }

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "height" -> {
                    val host = requireParentFragment() as TipConfigDialog
                    val decor = host.dialog?.window?.decorView ?: return null
                    host.resize((call.arguments as Int).dpToPx() + decor.paddingTop + decor.paddingBottom)
                }
                "mode" -> {
                    ReadBookConfig.titleMode = (call.arguments as Int).also { require(it in 0..2) }
                    postEvent(EventBus.UP_CONFIG, arrayListOf(5))
                }
                "edge" -> {
                    val i = requireNotNull(call.argument<Int>("index"))
                    sizes[i].set(requireNotNull(call.argument<Int>("value")).coerceIn(0, if (i == 0) 10 else 100))
                    postEvent(EventBus.UP_CONFIG, arrayListOf(8, 5))
                }
                "select" -> {
                    val field = call.argument<String>("field")
                    val i = requireNotNull(call.argument<Int>("index"))
                    with(ReadTipConfig) {
                        when (field) {
                            "header" -> headerMode = getHeaderModes(requireContext()).keys.elementAt(i)
                            "footer" -> footerMode = getFooterModes(requireContext()).keys.elementAt(i)
                            "slots" -> {
                                val index = requireNotNull(call.argument<Int>("slot"))
                                require(index in slots.indices)
                                val value = tipValues[i]
                                val updated = if (NativeCore.available) {
                                    NativeCore.tipSlots(IntArray(slots.size) { slots[it].get() }, index, value)
                                } else null
                                if (updated != null) {
                                    slots.forEachIndexed { j, slot -> slot.set(updated[j]) }
                                } else {
                                    if (value != none) slots.forEach { if (it.get() == value) it.set(none) }
                                    slots[index].set(value)
                                }
                            }
                            "color", "dividerColor" -> {
                                val text = field == "color"
                                val custom = if (text) 1 else 2
                                require(i in 0..custom)
                                if (i == custom) {
                                    ColorPickerDialog.newBuilder().setShowAlphaSlider(false)
                                        .setDialogType(ColorPickerDialog.TYPE_CUSTOM)
                                        .setDialogId(if (text) TIP_COLOR else TIP_DIVIDER_COLOR)
                                        .show(requireActivity())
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
