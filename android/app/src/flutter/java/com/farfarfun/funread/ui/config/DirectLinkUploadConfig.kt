package com.farfarfun.funread.ui.config

import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderListDialog
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.help.DirectLinkUpload
import com.farfarfun.funread.help.DirectLinkUpload.Rule
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonObject
import com.farfarfun.funread.utils.getClipText
import com.farfarfun.funread.utils.sendToClip
import com.farfarfun.funread.utils.toastOnUi
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.withContext

class DirectLinkUploadConfig : ReaderListDialog(fullWidth = true, height = 372) {
    override fun panel() = Panel()

    class Panel : ReaderPane("uploadRule") {
        override val labels = mapOf(
            "title" to R.string.direct_link_upload_config, "url" to R.string.upload_url,
            "rule" to R.string.download_url_rule, "summary" to R.string.summary,
            "compress" to R.string.is_compress, "test" to R.string.test,
            "more" to R.string.more_menu, "copy" to R.string.copy_rule, "paste" to R.string.paste_rule,
            "defaults" to R.string.import_default_rule, "copyText" to R.string.copy_text
        )

        private fun Rule.fields() = mapOf(
            "url" to uploadUrl, "rule" to downloadUrlRule, "summary" to summary, "compress" to compress
        )

        override fun settings() = mapOf(
            "current" to DirectLinkUpload.getRule().fields(),
            "defaults" to DirectLinkUpload.defaultRules.map { it.fields() }
        )

        override suspend fun handle(call: MethodCall): Any? {
            val host = requireParentFragment() as DirectLinkUploadConfig
            when (call.method) {
                "cancel" -> host.dismiss()
                "height" -> host.resize(call.arguments as Int)
                "copyText" -> requireContext().sendToClip(call.arguments as String)
                "paste" -> return runCatching {
                    val json = requireNotNull(requireContext().getClipText())
                    GSON.fromJsonObject<Rule>(json).getOrThrow().fields()
                }.onFailure { toastOnUi("剪贴板为空或格式不对") }.getOrNull()
                "copy", "test", "save" -> {
                    val rule = Rule(
                        call.argument<String>("url").orEmpty(),
                        call.argument<String>("rule").orEmpty(),
                        call.argument<String>("summary").orEmpty(),
                        call.argument<Boolean>("compress") == true
                    )
                    val error = when {
                        rule.uploadUrl.isBlank() -> "上传Url不能为空"
                        rule.downloadUrlRule.isBlank() -> "下载Url规则不能为空"
                        rule.summary.isBlank() -> "注释不能为空"
                        else -> null
                    }
                    if (error != null) {
                        toastOnUi(error)
                        return null
                    }
                    when (call.method) {
                        "copy" -> requireContext().sendToClip(GSON.toJson(rule))
                        "save" -> {
                            DirectLinkUpload.putConfig(rule)
                            host.dismiss()
                        }
                        "test" -> return try {
                            withContext(IO) {
                                DirectLinkUpload.upLoad("test.json", "{}", "application/json", rule)
                            }
                        } catch (e: CancellationException) {
                            throw e
                        } catch (e: Exception) {
                            e.localizedMessage ?: "ERROR"
                        }
                    }
                }
            }
            return null
        }
    }
}
