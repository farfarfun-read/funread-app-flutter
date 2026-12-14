package com.farfarfun.funread.ui.config

import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderListDialog
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.model.CheckSource
import com.farfarfun.funread.utils.putPrefString
import com.farfarfun.funread.utils.toastOnUi
import io.flutter.plugin.common.MethodCall

class CheckSourceConfig : ReaderListDialog(height = 256) {
    override fun panel() = Panel()

    class Panel : ReaderPane("checkSource") {
        override val labels = mapOf(
            "title" to R.string.check_source_config, "timeout" to R.string.check_source_timeout,
            "items" to R.string.check_source_item, "search" to R.string.search,
            "discover" to R.string.discovery, "info" to R.string.source_tab_info,
            "chapters" to R.string.chapter_list, "content" to R.string.main_body
        )

        override fun settings() = with(CheckSource) {
            mapOf(
                "seconds" to (timeout / 1000).toString(), "search" to checkSearch,
                "discover" to checkDiscovery, "info" to checkInfo,
                "chapters" to checkCategory, "content" to checkContent
            )
        }

        override suspend fun handle(call: MethodCall): Any? {
            val host = requireParentFragment() as CheckSourceConfig
            when (call.method) {
                "height" -> host.resize(call.arguments as Int)
                "cancel" -> host.dismiss()
                "save" -> {
                    val raw = call.argument<String>("seconds").orEmpty()
                    val seconds = raw.toLongOrNull()
                    if (seconds == null || seconds !in 1..Long.MAX_VALUE / 1000) {
                        val reason = when {
                            raw.isBlank() -> getString(R.string.cannot_empty)
                            seconds == null || seconds > Long.MAX_VALUE / 1000 -> " > " + Long.MAX_VALUE / 1000 + getString(R.string.seconds)
                            else -> getString(R.string.less_than) + "0" + getString(R.string.seconds)
                        }
                        toastOnUi(getString(R.string.timeout) + reason)
                        return null
                    }
                    val search = call.argument<Boolean>("search") == true
                    val discover = call.argument<Boolean>("discover") == true
                    val info = call.argument<Boolean>("info") == true
                    val chapters = call.argument<Boolean>("chapters") == true
                    val content = call.argument<Boolean>("content") == true
                    require((search || discover) && (!chapters || info) && (!content || chapters))
                    CheckSource.run {
                        timeout = seconds * 1000
                        checkSearch = search
                        checkDiscovery = discover
                        checkInfo = info
                        checkCategory = chapters
                        checkContent = content
                        putConfig()
                        putPrefString(PreferKey.checkSource, summary)
                    }
                    host.dismiss()
                }
            }
            return null
        }
    }
}
