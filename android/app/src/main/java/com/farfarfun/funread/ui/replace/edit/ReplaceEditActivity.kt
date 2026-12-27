package com.farfarfun.funread.ui.replace.edit

import android.content.Context
import android.content.Intent
import android.os.Bundle
import com.farfarfun.funread.R
import com.farfarfun.funread.api.saveReplacementRule
import com.farfarfun.funread.base.BaseActivity
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.databinding.FlutterReplaceEditBinding
import com.farfarfun.funread.lib.dialogs.SelectItem
import com.farfarfun.funread.ui.widget.keyboard.KeyboardPane
import com.farfarfun.funread.ui.widget.keyboard.KeyboardToolPop
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonObject
import com.farfarfun.funread.utils.getClipText
import com.farfarfun.funread.utils.sendToClip
import com.farfarfun.funread.utils.showHelp
import com.farfarfun.funread.utils.toastOnUi
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.withContext

/**
 * 编辑替换规则
 */
class ReplaceEditActivity : BaseActivity<FlutterReplaceEditBinding>(), KeyboardToolPop.CallBack {
    override val binding by viewBinding(FlutterReplaceEditBinding::inflate)
    private val editor get() = supportFragmentManager.findFragmentById(R.id.replace_edit_body) as? Editor
    private var session = 1L

    private fun target() = mapOf(
        "session" to session, "id" to intent.getLongExtra("id", 0L).takeIf { intent.hasExtra("id") },
        "pattern" to intent.getStringExtra("pattern").orEmpty(),
        "scope" to intent.getStringExtra("scope"), "isRegex" to intent.getBooleanExtra("isRegex", false)
    )

    companion object {

        fun startIntent(
            context: Context,
            id: Long? = null,
            pattern: String? = null,
            isRegex: Boolean = false,
            scope: String? = null
        ): Intent {
            val intent = Intent(context, ReplaceEditActivity::class.java)
            if (id != null) intent.putExtra("id", id)
            intent.putExtra("pattern", pattern)
            intent.putExtra("isRegex", isRegex)
            intent.putExtra("scope", scope)
            return intent
        }

    }

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        if (editor == null) {
            supportFragmentManager.beginTransaction().add(R.id.replace_edit_body, Editor()).commitNow()
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        session++
        editor?.send("open", target())
    }

    override fun sendText(text: String) {
        if (text.isNotBlank()) editor?.send("insert", text)
    }

    override fun helpActions(): List<SelectItem<String>> {
        return arrayListOf(
            SelectItem("正则教程", "regexHelp")
        )
    }

    override fun onHelpActionSelect(action: String) {
        when (action) {
            "regexHelp" -> showHelp("regexHelp")
        }
    }

    class Editor : KeyboardPane("replaceEdit") {
        private val host get() = requireActivity() as ReplaceEditActivity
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
                    return host.target()
                }
                "back" -> host.finish()
                "store" -> return withContext(IO) { appDb.readHandle() }
                "paste" -> {
                    val text = host.getClipText()
                    if (!text.isNullOrBlank()) return text
                    host.toastOnUi("剪贴板为空")
                }
                "invalid" -> host.toastOnUi("格式不对")
                "timeout" -> host.toastOnUi(getString(R.string.timeout_millisecond))
                "copy" -> host.sendToClip(call.arguments as String)
                "save" -> {
                    val session = host.session
                    if (call.argument<Number>("session")?.toLong() != session) return false
                    val id = host.intent.getLongExtra("id", 0L).takeIf { host.intent.hasExtra("id") }
                    try {
                        withContext(IO) {
                            val base = call.argument<String>("base")?.let { GSON.fromJsonObject<ReplaceRule>(it).getOrThrow() }
                            val draft = GSON.fromJsonObject<ReplaceRule>(call.argument<String>("draft")).getOrThrow()
                            require(base?.id == id && (id == null || id == draft.id))
                            saveReplacementRule(base, draft)
                        }
                        if (host.session == session) {
                            host.setResult(android.app.Activity.RESULT_OK)
                            host.finish()
                        }
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        if (host.session == session) host.toastOnUi("保存失败，${e.localizedMessage}")
                        return false
                    }
                    return true
                }
                "keyboardHelp" -> keyboardHelp()
                "help" -> host.showHelp("regexHelp")
                else -> error("Unknown replacement editor action")
            }
            return null
        }
    }
}
