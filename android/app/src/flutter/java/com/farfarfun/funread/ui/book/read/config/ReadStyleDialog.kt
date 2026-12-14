package com.farfarfun.funread.ui.book.read.config

import android.content.DialogInterface
import android.graphics.Bitmap
import android.view.ViewGroup
import androidx.core.graphics.drawable.toBitmap
import com.farfarfun.funread.R
import com.farfarfun.funread.utils.getCompatColor
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.lib.theme.getPrimaryTextColor
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.font.FontSelectDialog
import com.farfarfun.funread.utils.ChineseUtils
import com.farfarfun.funread.utils.ColorUtils
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.windowSize
import com.github.liuyueyi.quick.transfer.constants.TransType
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream

class ReadStyleDialog : ReaderBottomDialog(440), FontSelectDialog.CallBack {
    override fun panel() = Panel()

    override fun onDismiss(dialog: DialogInterface) {
        ReadBookConfig.save()
        super.onDismiss(dialog)
    }

    override val curFontPath get() = ReadBookConfig.textFont

    override fun selectFont(path: String) {
        if (path != curFontPath || path.isEmpty()) {
            ReadBookConfig.textFont = path
            postEvent(EventBus.UP_CONFIG, arrayListOf(2, 5))
        }
    }

    class Panel : ReaderPane("readStyle") {
        private val host get() = requireParentFragment() as ReadStyleDialog
        private val styles = ReadBookConfig.configList.toList()
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf(
            "weight" to R.string.text_font_weight_converter, "weightText" to R.string.font_weight_text,
            "font" to R.string.text_font, "indent" to R.string.text_indent,
            "converter" to R.string.chinese_converter, "padding" to R.string.padding,
            "tips" to R.string.information, "size" to R.string.text_size,
            "letters" to R.string.text_letter_spacing, "lines" to R.string.line_size,
            "paragraphs" to R.string.paragraph_size, "animation" to R.string.page_anim,
            "styles" to R.string.text_bg_style, "share" to R.string.share_layout,
            "minus" to R.string.reduce, "plus" to R.string.plus, "add" to R.string.add
        )
        private val menus = mapOf(
            "weight" to R.array.text_font_weight, "indent" to R.array.indent,
            "converter" to R.array.chinese_mode
        )

        private fun state() = with(ReadBookConfig) {
            mapOf(
                "values" to listOf(textSize - 5, (letterSpacing * 100).toInt() + 50,
                    lineSpacingExtra, paragraphSpacing),
                "share" to shareLayout, "selected" to styleSelect,
                "weight" to textBold, "converter" to AppConfig.chineseConverterType,
                "animation" to ReadBook.pageAnim()
            )
        }

        override fun settings() = state() + mapOf(
            "background" to bottomBackground,
            "checkFill" to requireContext().getCompatColor(R.color.background_menu),
            "checkEdge" to requireContext().getCompatColor(R.color.transparent30),
            "text" to requireContext().getPrimaryTextColor(ColorUtils.isColorLight(bottomBackground)),
            "minus" to requireContext().drawableBytes(R.drawable.ic_reduce),
            "plus" to requireContext().drawableBytes(R.drawable.ic_add),
            "options" to menus.mapValues { resources.getStringArray(it.value).toList() },
            "animations" to listOf(R.string.page_anim_cover, R.string.page_anim_slide,
                R.string.page_anim_simulation, R.string.page_anim_scroll, R.string.page_anim_none)
                .map { getString(it) },
            "styles" to styles.map { mapOf("name" to it.name.ifBlank { "文字" }, "color" to it.curTextColor()) }
        )

        private fun changeStyle(index: Int) {
            if (ReadBookConfig.styleSelect == index) return
            ReadBookConfig.styleSelect = index
            postEvent(EventBus.UP_CONFIG, arrayListOf(1, 2, 5))
            if (AppConfig.readBarStyleFollowPage) postEvent(EventBus.UPDATE_READ_ACTION_BAR, true)
        }

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "height" -> {
                    val limit = requireActivity().windowManager.windowSize.heightPixels
                    host.dialog?.window?.setLayout(ViewGroup.LayoutParams.MATCH_PARENT,
                        (call.arguments as Int).dpToPx().coerceIn(1, limit))
                    return null
                }
                "font" -> host.showDialogFragment<FontSelectDialog>()
                "tips" -> TipConfigDialog().show(host.childFragmentManager, "tipConfigDialog")
                "padding" -> {
                    host.dismissAllowingStateLoss()
                    host.reader.showPaddingConfig()
                }
                "edge" -> {
                    val v = call.argument<Int>("value") ?: return null
                    when (call.argument<Int>("index")) {
                        0 -> ReadBookConfig.textSize = v.coerceIn(0, 45) + 5
                        1 -> ReadBookConfig.letterSpacing = (v.coerceIn(0, 100) - 50) / 100f
                        2 -> ReadBookConfig.lineSpacingExtra = v.coerceIn(0, 20)
                        3 -> ReadBookConfig.paragraphSpacing = v.coerceIn(0, 20)
                        else -> return null
                    }
                    postEvent(EventBus.UP_CONFIG, arrayListOf(8, 5))
                    return null
                }
                "weight", "indent", "converter" -> {
                    val index = call.arguments as Int
                    require(index in resources.getStringArray(menus.getValue(call.method)).indices)
                    when (call.method) {
                        "weight" -> {
                            ReadBookConfig.textBold = index
                            postEvent(EventBus.UP_CONFIG, arrayListOf(8, 9, 6))
                        }
                        "indent" -> {
                            ReadBookConfig.paragraphIndent = "　".repeat(index)
                            postEvent(EventBus.UP_CONFIG, arrayListOf(8, 5))
                        }
                        else -> {
                            AppConfig.chineseConverterType = index
                            ChineseUtils.unLoad(*TransType.entries.toTypedArray())
                            postEvent(EventBus.UP_CONFIG, arrayListOf(5))
                        }
                    }
                }
                "animation" -> {
                    val mode = call.arguments as Int
                    require(mode in 0..4)
                    if (mode != ReadBook.pageAnim()) {
                        ReadBook.book?.setPageAnim(-1)
                        ReadBookConfig.pageAnim = mode
                        host.reader.upPageAnim()
                        ReadBook.loadContent(false)
                    }
                }
                "share" -> {
                    ReadBookConfig.shareLayout = call.arguments as Boolean
                    postEvent(EventBus.UP_CONFIG, arrayListOf(1, 2, 5))
                }
                "preview", "select", "edit" -> {
                    val index = call.arguments as Int
                    val item = styles.getOrNull(index) ?: return null
                    if (ReadBookConfig.configList.getOrNull(index) !== item) return null
                    if (call.method == "preview") return withContext(Dispatchers.IO) {
                        val output = ByteArrayOutputStream()
                        item.curBgDrawable(100, 150).toBitmap(100, 150)
                            .compress(Bitmap.CompressFormat.PNG, 100, output)
                        output.toByteArray()
                    }
                    changeStyle(index)
                    if (call.method == "edit") {
                        host.dismissAllowingStateLoss()
                        host.reader.showBgTextConfig()
                    }
                }
                "add" -> {
                    ReadBookConfig.configList.add(ReadBookConfig.Config())
                    changeStyle(ReadBookConfig.configList.lastIndex)
                    host.dismissAllowingStateLoss()
                    host.reader.showBgTextConfig()
                }
                else -> error("Unknown reader style action")
            }
            return state()
        }
    }
}
