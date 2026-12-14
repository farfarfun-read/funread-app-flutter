package com.farfarfun.funread.ui.book.toc.rule

import android.os.Bundle
import com.farfarfun.funread.R
import com.farfarfun.funread.base.RuleEditDialog
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.TxtTocRule
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonObject
import com.farfarfun.funread.utils.toastOnUi
import io.flutter.plugin.common.MethodCall
import java.util.regex.Pattern
import java.util.regex.PatternSyntaxException

class TxtTocRuleEditDialog() : RuleEditDialog() {
    constructor(id: Long?) : this() {
        if (id != null) arguments = Bundle().apply { putLong("id", id) }
    }

    interface Callback {
        fun saveTxtTocRule(txtTocRule: TxtTocRule)
    }

    override val emptyClipboard = "剪贴板为空"
    override val fieldLabels = mapOf(
        "title" to R.string.txt_toc_rule, "regex" to R.string.regex, "example" to R.string.example
    )
    private var current: TxtTocRule? = null

    private fun TxtTocRule.fields() = mapOf("name" to name, "regex" to rule, "example" to example)

    override fun load(): Map<String, String?> {
        current = arguments?.getLong("id")?.let { appDb.txtTocRuleDao.get(it) }
        return current?.fields().orEmpty()
    }

    override fun paste(text: String) = GSON.fromJsonObject<TxtTocRule>(text).getOrNull()?.fields()

    override fun draft(call: MethodCall): TxtTocRule {
        return (current ?: TxtTocRule()).copy(
            name = requireNotNull(call.argument<String>("name")),
            rule = requireNotNull(call.argument<String>("regex")),
            example = requireNotNull(call.argument<String>("example"))
        ).also { current = it }
    }

    override suspend fun save(): Boolean {
        val row = checkNotNull(current)
        if (row.name.isEmpty()) {
            toastOnUi("名称不能为空")
            return false
        }
        try {
            Pattern.compile(row.rule, Pattern.MULTILINE)
        } catch (ex: PatternSyntaxException) {
            AppLog.put("正则语法错误或不支持(txt)：${ex.localizedMessage}", ex, true)
            return false
        }
        val callback = (parentFragment as? Callback) ?: activity as? Callback
        callback?.saveTxtTocRule(row)
        return true
    }
}
