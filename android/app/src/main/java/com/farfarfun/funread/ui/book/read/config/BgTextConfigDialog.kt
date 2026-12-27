package com.farfarfun.funread.ui.book.read.config

import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.help.DefaultData
import com.farfarfun.funread.help.book.isImage
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.lib.theme.getPrimaryTextColor
import com.farfarfun.funread.lib.theme.getSecondaryTextColor
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.book.read.ReadBookActivity
import com.farfarfun.funread.utils.ColorUtils
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.windowSize
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

class BgTextConfigDialog : ReaderBackgroundDialog(R.layout.dialog_flutter_content) {
    private val panel get() = childFragmentManager.findFragmentById(R.id.dialog_flutter_content) as? Panel
    private var height = 328

    override fun onStart() {
        super.onStart()
        resize(height)
    }

    private fun resize(dp: Int) {
        height = dp
        val limit = requireActivity().windowManager.windowSize.heightPixels
        dialog?.window?.setLayout(ViewGroup.LayoutParams.MATCH_PARENT, dp.dpToPx().coerceIn(1, limit))
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        (activity as ReadBookActivity).bottomDialog++
        view.setBackgroundColor(bottomBackground)
        if (panel == null) {
            childFragmentManager.beginTransaction().add(R.id.dialog_flutter_content, Panel()).commitNow()
        }
    }

    override fun importNetConfigAlert() {
        panel?.askUrl()
    }

    class Panel : ReaderPane("readerBackground") {
        private val host get() = requireParentFragment() as BgTextConfigDialog
        private val images by lazy { requireContext().assets.list("bg").orEmpty() }

        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf(
            "name" to R.string.style_name, "edit" to R.string.edit, "restore" to R.string.restore,
            "dark" to R.string.dark_status_icon, "underline" to R.string.text_underline,
            "textColor" to R.string.text_color, "bgColor" to R.string.bg_color,
            "import" to R.string.import_str, "export" to R.string.export_str,
            "alpha" to R.string.bg_alpha, "images" to R.string.bg_image, "image" to R.string.select_image
        )

        fun askUrl() = channel.invokeMethod("url", null)

        private fun state() = with(ReadBookConfig.durConfig) {
            mapOf("name" to name, "dark" to curStatusIconDark(), "underline" to underline,
                "alpha" to bgAlpha.coerceIn(0, 100))
        }

        override fun settings(): Map<String, Any> {
            val context = requireContext()
            val light = ColorUtils.isColorLight(bottomBackground)
            return state() + mapOf(
                "background" to bottomBackground, "text" to context.getPrimaryTextColor(light),
                "secondary" to context.getSecondaryTextColor(light), "comic" to (ReadBook.book?.isImage == true),
                "presets" to DefaultData.readConfigs.map { it.name },
                "images" to images.map { it.substringBeforeLast('.') },
                "icons" to mapOf("edit" to R.drawable.ic_edit, "image" to R.drawable.ic_image,
                    "import" to R.drawable.ic_import, "export" to R.drawable.ic_export,
                    "delete" to R.drawable.ic_clear_all).mapValues { context.drawableBytes(it.value) }
            )
        }

        override suspend fun handle(call: MethodCall): Any? {
            val current = ReadBookConfig.durConfig
            when (call.method) {
                "height" -> host.resize(call.arguments as Int)
                "edit" -> current.name = call.arguments as String
                "url" -> host.importNetConfig(call.arguments as String)
                "restore" -> {
                    val preset = DefaultData.readConfigs.getOrNull(call.arguments as Int) ?: return null
                    ReadBookConfig.durConfig = preset.copy()
                    postEvent(EventBus.UP_CONFIG, arrayListOf(1, 2, 5))
                    return state()
                }
                "dark" -> {
                    current.setCurStatusIconDark(call.arguments as Boolean)
                    (activity as? ReadBookActivity)?.upSystemUiVisibility()
                }
                "underline" -> if (ReadBook.book?.isImage != true) {
                    current.underline = call.arguments as Boolean
                    postEvent(EventBus.UP_CONFIG, arrayListOf(6, 9, 11))
                }
                "textColor", "bgColor" -> host.chooseColor(call.method == "textColor")
                "import" -> host.chooseImport()
                "export" -> host.chooseExport()
                "delete" -> host.deleteStyle()
                "alpha", "release" -> {
                    if (call.method == "alpha") ReadBookConfig.config.bgAlpha = (call.arguments as Int).coerceIn(0, 100)
                    postEvent(EventBus.UP_CONFIG, arrayListOf(3))
                }
                "image" -> host.chooseImage()
                "preview", "background" -> {
                    val name = images.getOrNull(call.arguments as Int) ?: return null
                    if (call.method == "preview") {
                        val assets = requireContext().assets
                        return withContext(Dispatchers.IO) { assets.open("bg/$name").use { it.readBytes() } }
                    }
                    current.setCurBg(1, name)
                    postEvent(EventBus.UP_CONFIG, arrayListOf(1))
                }
                else -> error("Unknown background action")
            }
            return null
        }
    }
}
