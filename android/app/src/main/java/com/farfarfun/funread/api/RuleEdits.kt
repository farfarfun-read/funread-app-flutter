package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.DictRule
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
