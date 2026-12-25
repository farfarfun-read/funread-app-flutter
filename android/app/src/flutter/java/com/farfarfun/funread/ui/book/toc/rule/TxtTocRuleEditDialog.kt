package com.farfarfun.funread.ui.book.toc.rule

import android.os.Bundle
import com.farfarfun.funread.R
import com.farfarfun.funread.base.RuleEditDialog
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.api.tocRule
import com.farfarfun.funread.api.saveTocRule
import com.farfarfun.funread.data.entities.TxtTocRule
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonObject
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.withContext
import io.flutter.plugin.common.MethodCall
import java.util.regex.PatternSyntaxException

class TxtTocRuleEditDialog() : RuleEditDialog() {
    constructor(id: Long?) : this() {
        if (id != null) arguments = Bundle().apply { putLong("id", id) }
    }

    override val emptyClipboard = "剪贴板为空"
    override val fieldLabels = mapOf(
        "title" to R.string.txt_toc_rule, "regex" to R.string.regex, "example" to R.string.example
    )
    private var current: TxtTocRule? = null

    private fun TxtTocRule.fields() = mapOf("name" to name, "regex" to rule, "example" to example)

    override fun load(): Map<String, String?> {
        current = arguments?.getLong("id")?.let { tocRule(it) }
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
        val id = arguments?.getLong("id")
        try {
            withContext(IO) { saveTocRule(id, row) }
        } catch (ex: PatternSyntaxException) {
            AppLog.put("正则语法错误或不支持(txt)：${ex.localizedMessage}", ex, true)
            return false
        }
        return true
    }
}
