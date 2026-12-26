package com.farfarfun.funread.ui.config

import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderListDialog
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.help.config.ThemeConfig
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.getClipText
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.share
import com.farfarfun.funread.utils.toastOnUi
import io.flutter.plugin.common.MethodCall

class ThemeListDialog : ReaderListDialog() {
    override fun panel() = Panel()

    override fun onStart() {
        super.onStart()
        setLayout(0.9f, 0.9f)
    }

    class Panel : ReaderPane("themes") {
        override val labels = mapOf(
            "title" to R.string.theme_list, "share" to R.string.share, "confirm" to R.string.sure_del,
            "yes" to R.string.yes, "no" to R.string.no
        )
        private var themes = emptyList<ThemeConfig.Config>()
        private var revision = 0

        private fun rows(): Map<String, Any> {
            themes = ThemeConfig.configList.toList()
            return mapOf("revision" to ++revision, "titles" to themes.map { it.themeName })
        }

        override fun settings() = rows() + mapOf(
            "share" to requireContext().drawableBytes(R.drawable.ic_share),
            "delete" to requireContext().drawableBytes(R.drawable.ic_clear_all)
        )

        override suspend fun handle(call: MethodCall): Any? {
            val context = requireContext()
            if (call.method == "import") {
                val json = context.getClipText() ?: return null
                if (!ThemeConfig.addConfig(json)) {
                    toastOnUi("格式不对,添加失败")
                    return null
                }
                return rows()
            }
            val index = call.argument<Int>("index") ?: return null
            val item = themes.getOrNull(index) ?: return null
            if (call.argument<Int>("revision") != revision || ThemeConfig.configList.getOrNull(index) !== item) {
                return rows()
            }
            when (call.method) {
                "apply" -> ThemeConfig.applyConfig(context, item)
                "share" -> context.share(GSON.toJson(item), "主题分享")
                "delete" -> {
                    ThemeConfig.delConfig(index)
                    return rows()
                }
            }
            return null
        }
    }
}
