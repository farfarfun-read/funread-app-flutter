package com.farfarfun.funread.ui.dict.rule

import android.os.Bundle
import com.farfarfun.funread.R
import com.farfarfun.funread.base.RuleEditDialog
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.DictRule
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonObject
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.withContext

class DictRuleEditDialog() : RuleEditDialog() {
    constructor(name: String) : this() {
        arguments = Bundle().apply { putString("name", name) }
    }

    private var original: DictRule? = null
    private lateinit var rule: DictRule
    override val emptyClipboard = "剪贴板没有内容"
    override val fieldLabels = mapOf(
        "title" to R.string.dict_rule, "url" to R.string.url_rule, "show" to R.string.show_rule
    )

    private fun DictRule.fields() = mapOf("name" to name, "url" to urlRule, "show" to showRule)

    override fun load(): Map<String, String> {
        original = arguments?.getString("name")?.let { appDb.dictRuleDao.getByName(it) }
        return (original ?: DictRule()).fields()
    }

    override fun paste(text: String) = GSON.fromJsonObject<DictRule>(text).getOrNull()?.fields()

    override fun draft(call: MethodCall): DictRule {
        rule = (original ?: DictRule()).copy(
            name = requireNotNull(call.argument<String>("name")),
            urlRule = requireNotNull(call.argument<String>("url")),
            showRule = requireNotNull(call.argument<String>("show"))
        )
        return rule
    }

    override suspend fun save(): Boolean = withContext(IO) {
        appDb.runInTransaction {
            original?.let { appDb.dictRuleDao.delete(it) }
            appDb.dictRuleDao.insert(rule)
        }
        true
    }
}
