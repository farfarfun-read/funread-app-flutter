package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.ReplaceRule
import java.util.regex.Pattern

internal fun dictionaryRule(name: String) = appDb.dictRuleDao.getByName(name)

internal fun checkWrite(editing: Boolean, exists: Boolean, sameKey: Boolean, occupied: Boolean) {
    when (ruleWrite(editing, exists, sameKey, occupied)) {
        0 -> Unit
        1 -> error("规则已删除，请重新打开")
        2 -> error("规则已存在，请勿覆盖")
        else -> error("无法保存规则")
    }
}

internal fun saveRule(original: String?, toc: Boolean, draft: Map<String, Any>) {
    if (toc) {
        require((draft["name"] as String).isNotEmpty()) { "名称不能为空" }
        Pattern.compile(draft["rule"] as String, Pattern.MULTILINE)
        appDb.changeRules("saveToc", original?.toLong(), draft)
    } else appDb.changeRules("saveDict", original, draft)
}

internal fun replacementRule(id: Long): ReplaceRule =
    checkNotNull(appDb.replaceRuleDao.findById(id)) { "规则已删除，请重新打开" }

// ReplaceRule.equals compares ids. Only visible fields can conflict with an editor.
internal fun ReplaceRule.sameContent(other: ReplaceRule) =
    name == other.name && pattern == other.pattern && replacement == other.replacement &&
        scope.orEmpty() == other.scope.orEmpty() && excludeScope.orEmpty() == other.excludeScope.orEmpty() &&
        scopeTitle == other.scopeTitle && scopeContent == other.scopeContent &&
        isRegex == other.isRegex && timeoutMillisecond == other.timeoutMillisecond

internal fun saveReplacementRule(original: ReplaceRule?, draft: ReplaceRule) {
    draft.checkValid()
    appDb.changeRules("saveReplacement", original, draft)
    ContentRules.invalidate()
}

internal fun currentReplacementSelection(rows: Collection<ReplaceRule>): List<ReplaceRule> {
    val current = rows.map { it.id }.chunked(900)
        .flatMap { appDb.replaceRuleDao.findByIds(*it.toLongArray()) }.associateBy { it.id }
    return rows.map { row ->
        val saved = current[row.id]
        check(saved != null && saved.sameContent(row)) { "所选规则已变更，请重新选择" }
        saved
    }
}

internal fun deleteReplacementRules(rows: List<ReplaceRule>) {
    appDb.changeRules("deleteReplacements", rows, null)
    ContentRules.invalidate()
}
