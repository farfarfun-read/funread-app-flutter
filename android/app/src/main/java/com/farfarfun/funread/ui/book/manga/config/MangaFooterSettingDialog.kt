package com.farfarfun.funread.ui.book.manga.config

import android.content.DialogInterface
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.utils.postEvent
import io.flutter.plugin.common.MethodCall

class MangaFooterSettingDialog : MangaSettingsDialog() {
    private var draft = AppConfig.mangaFooterConfig

    override fun panel() = Panel()

    override fun onStart() {
        super.onStart()
        resize(400)
    }

    override fun onDismiss(dialog: DialogInterface) {
        super.onDismiss(dialog)
        AppConfig.mangaFooterConfig = draft
    }

    class Panel : ReaderPane("mangaFooter") {
        private val host get() = requireParentFragment() as MangaFooterSettingDialog
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf(
            "title" to R.string.manga_footer_config, "chapters" to R.string.manga_header_chapter,
            "chapterLabel" to R.string.manga_check_chapter_label, "chapter" to R.string.manga_check_chapter,
            "name" to R.string.manga_check_chapter_name, "pages" to R.string.manga_header_page,
            "pageLabel" to R.string.manga_check_page_label, "page" to R.string.manga_check_page_number,
            "progress" to R.string.manga_header_progress, "ratioLabel" to R.string.manga_check_progress_label,
            "ratio" to R.string.manga_check_progress, "footer" to R.string.manga_header_footer,
            "show" to R.string.show, "hide" to R.string.hide, "left" to R.string.manga_radio_left,
            "center" to R.string.manga_radio_center
        )

        override fun settings() = mapOf("saved" to host.draft)

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "height" -> host.resize(call.arguments as Int)
                "draft" -> host.draft = call.arguments as String
                "preview" -> {
                    host.draft = call.arguments as String
                    postEvent(EventBus.UP_MANGA_CONFIG, host.draft)
                }
                else -> error("Unknown footer action")
            }
            return null
        }
    }
}
