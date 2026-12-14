package com.farfarfun.funread.base

import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import com.farfarfun.funread.R
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.getClipText
import com.farfarfun.funread.utils.sendToClip
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.toastOnUi
import io.flutter.embedding.android.TransparencyMode
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.withContext

abstract class RuleEditDialog : BaseDialogFragment(R.layout.dialog_flutter_content, true) {
    protected abstract val fieldLabels: Map<String, Int>
    protected abstract val emptyClipboard: String
    protected abstract fun load(): Map<String, String?>
    protected abstract fun paste(text: String): Map<String, String?>?
    protected abstract fun draft(call: MethodCall): Any
    protected abstract suspend fun save(): Boolean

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
        override val labels get() = host.fieldLabels + mapOf(
            "name" to R.string.name, "save" to R.string.action_save, "copy" to R.string.copy_rule,
            "paste" to R.string.paste_rule, "more" to R.string.more_menu
        )
        override fun settings() = mapOf(
            "card" to requireContext().getColor(R.color.background_card),
            "save" to requireContext().drawableBytes(R.drawable.ic_save)
        )

        override suspend fun handle(call: MethodCall): Any? {
            val dialog = host
            val context = requireContext()
            when (call.method) {
                "load" -> return withContext(IO) { dialog.load() }
                "paste" -> {
                    val text = context.getClipText()
                    if (text.isNullOrBlank()) {
                        context.toastOnUi(dialog.emptyClipboard)
                        return null
                    }
                    val fields = withContext(IO) { dialog.paste(text) }
                    if (fields == null) context.toastOnUi("格式不对")
                    return fields
                }
                "copy" -> context.sendToClip(GSON.toJson(dialog.draft(call)))
                "save" -> {
                    dialog.draft(call)
                    if (!dialog.save()) return false
                    dialog.dismissAllowingStateLoss()
                }
                "cancel" -> dialog.dismissAllowingStateLoss()
                else -> error("Unknown rule editor action")
            }
            return null
        }
    }
}
