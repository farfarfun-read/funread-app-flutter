package com.farfarfun.funread.ui.replace.edit

import androidx.activity.viewModels
import com.farfarfun.funread.R
import com.farfarfun.funread.ui.widget.keyboard.KeyboardPane
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.databinding.FlutterReplaceEditBinding
import com.farfarfun.funread.ui.widget.keyboard.KeyboardToolPop
import com.farfarfun.funread.utils.showHelp
import com.farfarfun.funread.utils.toastOnUi
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import io.flutter.plugin.common.MethodCall

abstract class ReplaceEditForm : VMBaseActivity<FlutterReplaceEditBinding, ReplaceEditViewModel>(),
    KeyboardToolPop.CallBack {
    override val binding by viewBinding(FlutterReplaceEditBinding::inflate)
    override val viewModel by viewModels<ReplaceEditViewModel>()
    private val editor get() = supportFragmentManager.findFragmentById(R.id.replace_edit_body) as? Editor
    private var fields: Map<String, Any>? = null

    protected abstract fun submit(rule: ReplaceRule, save: Boolean)

    protected fun initForm() {
        if (editor == null) {
            supportFragmentManager.beginTransaction().add(R.id.replace_edit_body, Editor()).commitNow()
        }
    }

    protected fun upReplaceView(rule: ReplaceRule) {
        fields = mapOf(
            "session" to viewModel.session,
            "name" to rule.name, "group" to rule.group.orEmpty(), "pattern" to rule.pattern,
            "regex" to rule.isRegex, "replacement" to rule.replacement,
            "title" to rule.scopeTitle, "content" to rule.scopeContent,
            "scope" to rule.scope.orEmpty(), "exclude" to rule.excludeScope.orEmpty(),
            "timeout" to rule.timeoutMillisecond.toString()
        )
        editor?.send("fill", fields)
    }

    override fun sendText(text: String) {
        if (text.isNotBlank()) editor?.send("insert", text)
    }

    private fun draft(call: MethodCall) {
        if (call.argument<Number>("session")?.toLong() != viewModel.session) return
        val original = viewModel.replaceRule ?: return
        fun text(key: String) = requireNotNull(call.argument<String>(key))
        fun checked(key: String) = requireNotNull(call.argument<Boolean>(key))
        val timeout = text("timeout").ifEmpty { "3000" }.toLongOrNull()
        if (timeout == null) {
            toastOnUi(getString(R.string.timeout_millisecond))
            return
        }
        // Pasting a rule replaces the visible fields but keeps the original identity and order.
        val row = original.copy(
            name = text("name"), group = text("group"), pattern = text("pattern"),
            isRegex = checked("regex"), replacement = text("replacement"),
            scopeTitle = checked("title"), scopeContent = checked("content"),
            scope = text("scope"), excludeScope = text("exclude"), timeoutMillisecond = timeout
        )
        submit(row, checked("save"))
    }

    class Editor : KeyboardPane("replaceEdit") {
        private val host get() = requireActivity() as ReplaceEditForm
        private var ready = false
        override fun shouldAttachEngineToActivity() = true
        override val labels = mapOf(
            "editor" to R.string.replace_rule_edit, "save" to R.string.action_save,
            "copy" to R.string.copy_rule, "paste" to R.string.paste_rule, "more" to R.string.more_menu,
            "name" to R.string.replace_rule_summary, "group" to R.string.group,
            "pattern" to R.string.replace_rule, "regex" to R.string.use_regex,
            "help" to R.string.help, "replacement" to R.string.replace_to,
            "title" to R.string.scope_title, "content" to R.string.scope_content,
            "scope" to R.string.replace_scope, "exclude" to R.string.replace_exclude_scope,
            "timeout" to R.string.timeout_millisecond
        )
        override fun settings() = mapOf(
            "help" to requireContext().drawableBytes(R.drawable.ic_help),
            "saveIcon" to requireContext().drawableBytes(R.drawable.ic_save)
        )

        fun send(method: String, value: Any?) {
            if (ready) channel.invokeMethod(method, value)
        }

        override fun onDestroyView() {
            ready = false
            super.onDestroyView()
        }

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "ready" -> {
                    ready = true
                    watchKeys()
                    return host.fields
                }
                "back" -> host.finish()
                "paste" -> host.viewModel.pasteRule(host::upReplaceView)
                "submit" -> host.draft(call)
                "keyboardHelp" -> keyboardHelp()
                "help" -> host.showHelp("regexHelp")
                else -> error("Unknown replacement editor action")
            }
            return null
        }
    }
}
