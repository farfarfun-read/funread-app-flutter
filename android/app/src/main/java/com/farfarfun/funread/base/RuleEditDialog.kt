package com.farfarfun.funread.base

import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import com.farfarfun.funread.R
import com.farfarfun.funread.api.saveRule
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.appDb
import java.util.regex.PatternSyntaxException
import com.farfarfun.funread.utils.getClipText
import com.farfarfun.funread.utils.sendToClip
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.toastOnUi
import io.flutter.embedding.android.TransparencyMode
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.withContext

abstract class RuleEditDialog(private val toc: Boolean) : BaseDialogFragment(R.layout.dialog_flutter_content, true) {
    private val original get() = arguments?.getString("original")

    override fun onStart() {
        super.onStart()
        setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (childFragmentManager.findFragmentById(R.id.dialog_flutter_content) == null) {
            childFragmentManager.beginTransaction().add(R.id.dialog_flutter_content, Editor()).commitNow()
        }
    }

    class Editor : ReaderPane("ruleEdit") {
        private val host get() = requireParentFragment() as RuleEditDialog
        override fun getTransparencyMode() = TransparencyMode.transparent
        override fun shouldAttachEngineToActivity() = false
        override val labels get() = mapOf(
            "name" to R.string.name, "save" to R.string.action_save, "copy" to R.string.copy_rule,
            "paste" to R.string.paste_rule, "more" to R.string.more_menu
        ) + if (host.toc) mapOf(
            "title" to R.string.txt_toc_rule, "regex" to R.string.regex, "example" to R.string.example
        ) else mapOf(
            "title" to R.string.dict_rule, "url" to R.string.url_rule, "show" to R.string.show_rule
        )
        override fun settings() = mapOf(
            "original" to host.original.orEmpty(), "editing" to (host.original != null),
            "card" to requireContext().getColor(R.color.background_card),
            "save" to requireContext().drawableBytes(R.drawable.ic_save)
        )

        override suspend fun handle(call: MethodCall): Any? {
            val dialog = host
            val context = requireContext()
            when (call.method) {
                "store" -> return withContext(IO) { appDb.readHandle() }
                "paste" -> {
                    val text = context.getClipText()
                    if (!text.isNullOrBlank()) return text
                    context.toastOnUi(if (dialog.toc) "剪贴板为空" else "剪贴板没有内容")
                }
                "invalid" -> context.toastOnUi("格式不对")
                "copy" -> context.sendToClip(call.arguments as String)
                "save" -> {
                    val key = dialog.original
                    @Suppress("UNCHECKED_CAST")
                    val draft = call.arguments as Map<String, Any>
                    try {
                        withContext(IO) { saveRule(key, dialog.toc, draft) }
                    } catch (ex: PatternSyntaxException) {
                        AppLog.put("正则语法错误或不支持(txt)：${ex.localizedMessage}", ex, true)
                        return false
                    }
                    dialog.dismissAllowingStateLoss()
                }
                "cancel" -> dialog.dismissAllowingStateLoss()
                else -> error("Unknown rule editor action")
            }
            return null
        }
    }
}
