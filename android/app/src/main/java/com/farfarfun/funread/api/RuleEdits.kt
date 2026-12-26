package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.DictRule
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.data.entities.TxtTocRule
import java.util.regex.Pattern

internal fun dictionaryRules() = appDb.dictRuleDao.flowAll()
internal fun tocRules() = appDb.txtTocRuleDao.observeAll()
internal fun deleteDictionaryRules(rows: Array<out DictRule>) = appDb.dictRuleDao.delete(*rows)
internal fun deleteTocRules(rows: Array<out TxtTocRule>) = appDb.txtTocRuleDao.delete(*rows)

internal fun dictionaryRule(name: String) = appDb.dictRuleDao.getByName(name)
internal fun tocRule(id: Long) = appDb.txtTocRuleDao.get(id)

internal fun checkWrite(editing: Boolean, exists: Boolean, sameKey: Boolean, occupied: Boolean) {
    when (ruleWrite(editing, exists, sameKey, occupied)) {
        0 -> Unit
        1 -> error("规则已删除，请重新打开")
        2 -> error("规则已存在，请勿覆盖")
        else -> error("无法保存规则")
    }
}

internal fun saveDictionaryRule(original: String?, draft: DictRule) {
    val dao = appDb.dictRuleDao
    appDb.runInTransaction {
        val current = original?.let(::dictionaryRule)
        val same = original == draft.name
        checkWrite(original != null, current != null, same, !same && dictionaryRule(draft.name) != null)
        if (current == null) {
            dao.insert(draft)
        } else {
            dao.edit(current.name, draft.name, draft.urlRule, draft.showRule)
        }
    }
}

internal fun saveTocRule(original: Long?, draft: TxtTocRule) {
    require(draft.name.isNotEmpty()) { "名称不能为空" }
    Pattern.compile(draft.rule, Pattern.MULTILINE)
    val dao = appDb.txtTocRuleDao
    appDb.runInTransaction {
        require(original == null || original == draft.id)
        val exists = tocRule(draft.id) != null
        checkWrite(original != null, exists, original == draft.id, exists)
        if (original == null) dao.insert(draft)
        else dao.edit(original, draft.name, draft.rule, draft.example)
    }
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
    val dao = appDb.replaceRuleDao
    appDb.runInTransaction {
        require(original == null || original.id == draft.id)
        val current = dao.findById(draft.id)
        checkWrite(original != null, current != null, original?.id == draft.id, current != null)
        if (original == null) {
            val order = dao.maxOrder
            check(order < Int.MAX_VALUE) { "规则序号超出范围" }
            dao.insert(draft.copy(order = order + 1))
        } else {
            checkNotNull(current)
            val groupChanged = original.group.orEmpty() != draft.group.orEmpty()
            check(current.sameContent(original) && (!groupChanged || current.group == original.group)) {
                "规则已变更，请重新打开"
            }
            dao.update(draft.copy(
                order = current.order, isEnabled = current.isEnabled,
                group = if (groupChanged) draft.group else current.group,
                scope = if (draft.scope.orEmpty() == original.scope.orEmpty()) current.scope else draft.scope,
                excludeScope = if (draft.excludeScope.orEmpty() == original.excludeScope.orEmpty())
                    current.excludeScope else draft.excludeScope
            ))
        }
    }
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
    appDb.runInTransaction {
        val current = currentReplacementSelection(rows)
        check(rows.indices.all { current[it].group == rows[it].group }) { "所选规则分组已变更，请重新选择" }
        appDb.replaceRuleDao.delete(*current.toTypedArray())
    }
    ContentRules.invalidate()
}
