package com.farfarfun.funread.ui.config

import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderListDialog
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.model.BookCover
import com.farfarfun.funread.utils.toastOnUi
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.withContext

class CoverRuleConfigDialog : ReaderListDialog(fullWidth = true, height = 312) {
    override fun panel() = Panel()

    class Panel : ReaderPane("coverRule") {
        override val labels = mapOf(
            "title" to R.string.cover_config, "enable" to R.string.enable,
            "url" to R.string.r_search_url, "rule" to R.string.rule_cover_url,
            "reset" to R.string.btn_default_s
        )

        override suspend fun handle(call: MethodCall): Any? {
            val host = requireParentFragment() as CoverRuleConfigDialog
            when (call.method) {
                "load" -> return withContext(IO) {
                    val config = BookCover.getCoverRule()
                    mapOf("enable" to config.enable, "url" to config.searchUrl, "rule" to config.coverRule)
                }
                "height" -> host.resize(call.arguments as Int)
                "cancel" -> host.dismissAllowingStateLoss()
                "reset" -> {
                    BookCover.delCoverRule()
                    host.dismissAllowingStateLoss()
                }
                "save" -> {
                    val url = call.argument<String>("url")
                    val rule = call.argument<String>("rule")
                    if (url.isNullOrBlank() || rule.isNullOrBlank()) {
                        toastOnUi("搜索url和cover规则不能为空")
                        return null
                    }
                    BookCover.saveCoverRule(BookCover.CoverRule(call.argument<Boolean>("enable") == true, url, rule))
                    host.dismissAllowingStateLoss()
                }
            }
            return null
        }
    }
}
