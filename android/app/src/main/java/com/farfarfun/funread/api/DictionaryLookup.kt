package com.farfarfun.funread.api

import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.DictRule
import kotlin.coroutines.coroutineContext
import kotlinx.coroutines.ensureActive

internal fun enabledDictionaries() = appDb.dictRuleDao.enabled

internal suspend fun lookupDictionary(
    rule: DictRule,
    word: String,
    search: suspend (DictRule, String) -> String = { current, input -> current.search(input) }
): String {
    fun requireCurrent() {
        val now = dictionaryRule(rule.name)
        check(now != null && now.enabled && now.urlRule == rule.urlRule && now.showRule == rule.showRule) {
            "词典规则已变更，请重新打开"
        }
    }
    require(word.isNotEmpty())
    requireCurrent()
    val result = search(rule, word)
    coroutineContext.ensureActive()
    requireCurrent()
    return result
}
