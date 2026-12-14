package com.farfarfun.funread.ui.dict.rule

import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.DictRule
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonObject
import com.farfarfun.funread.utils.getClipText
import com.farfarfun.funread.utils.sendToClip
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.toastOnUi
import io.flutter.embedding.android.TransparencyMode
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.withContext

class DictRuleEditDialog() : BaseDialogFragment(R.layout.dialog_flutter_content, true) {
    constructor(name: String) : this() {
        arguments = Bundle().apply { putString("name", name) }
    }

    override fun onStart() {
        super.onStart()
        setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (childFragmentManager.findFragmentById(R.id.dialog_flutter_content) == null) {
            childFragmentManager.beginTransaction().add(R.id.dialog_flutter_content, Editor()).commitNow()
        }
    }

    class Editor : ReaderPane("dictEdit") {
        private val host get() = requireParentFragment() as DictRuleEditDialog
        private var original: DictRule? = null
        override fun getTransparencyMode() = TransparencyMode.transparent
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf(
            "title" to R.string.dict_rule, "name" to R.string.name, "url" to R.string.url_rule,
            "show" to R.string.show_rule, "save" to R.string.action_save, "copy" to R.string.copy_rule,
            "paste" to R.string.paste_rule, "more" to R.string.more_menu
        )
        override fun settings() = mapOf(
            "card" to requireContext().getColor(R.color.background_card),
            "save" to requireContext().drawableBytes(R.drawable.ic_save)
        )

        private fun DictRule.fields() = mapOf("name" to name, "url" to urlRule, "show" to showRule)

        override suspend fun handle(call: MethodCall): Any? {
            val context = requireContext()
            when (call.method) {
                "load" -> {
                    val name = host.arguments?.getString("name")
                    original = name?.let { withContext(IO) { appDb.dictRuleDao.getByName(it) } }
                    return (original ?: DictRule()).fields()
                }
                "paste" -> {
                    val text = context.getClipText()
                    if (text.isNullOrBlank()) {
                        context.toastOnUi("剪贴板没有内容")
                        return null
                    }
                    val rule = withContext(IO) { GSON.fromJsonObject<DictRule>(text).getOrNull() }
                    if (rule == null) context.toastOnUi("格式不对")
                    return rule?.fields()
                }
                "copy", "save" -> {
                    // Pasting changes the three text fields, never the row's enabled flag or order.
                    val previous = original
                    val rule = (previous ?: DictRule()).copy(
                        name = requireNotNull(call.argument<String>("name")),
                        urlRule = requireNotNull(call.argument<String>("url")),
                        showRule = requireNotNull(call.argument<String>("show"))
                    )
                    if (call.method == "copy") {
                        context.sendToClip(GSON.toJson(rule))
                        return null
                    }
                    withContext(IO) {
                        appDb.runInTransaction {
                            previous?.let { appDb.dictRuleDao.delete(it) }
                            appDb.dictRuleDao.insert(rule)
                        }
                    }
                    host.dismissAllowingStateLoss()
                }
                "cancel" -> host.dismissAllowingStateLoss()
                else -> error("Unknown dictionary editor action")
            }
            return null
        }
    }
}
