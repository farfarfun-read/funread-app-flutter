package com.farfarfun.funread.ui.replace

import android.app.Application
import com.farfarfun.funread.api.enableReplaceRules
import com.farfarfun.funread.api.reorderReplaceRules
import com.farfarfun.funread.api.OrderMode
import com.farfarfun.funread.api.moveReplaceRules
import com.farfarfun.funread.api.GroupList
import com.farfarfun.funread.api.changeGroup
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.ReplaceRule

/**
 * 替换规则数据修改
 * 修改数据要copy,直接修改会导致界面不刷新
 */
class ReplaceRuleViewModel(application: Application) : BaseViewModel(application) {

    fun delete(rule: ReplaceRule) {
        execute {
            appDb.replaceRuleDao.delete(rule)
        }
    }

    fun toTop(rule: ReplaceRule) = move(listOf(rule), true, OrderMode.Selection)
    fun toBottom(rule: ReplaceRule) = move(listOf(rule), false, OrderMode.Selection)
    fun topSelect(rules: List<ReplaceRule>) = move(rules, true, OrderMode.ReplaceBatch)
    fun bottomSelect(rules: List<ReplaceRule>) = move(rules, false, OrderMode.ReplaceBatch)

    private fun move(rules: List<ReplaceRule>, top: Boolean, mode: OrderMode) {
        execute { moveReplaceRules(rules, top, mode) }
    }

    fun upOrder(moved: Map<ReplaceRule, Int>) {
        execute { reorderReplaceRules(moved, renumber = true) }
    }

    fun enable(rows: List<ReplaceRule>, enabled: Boolean) {
        execute { enableReplaceRules(rows, enabled) }
    }

    fun reorder(changes: Map<ReplaceRule, Int>) {
        execute { reorderReplaceRules(changes) }
    }

    fun delSelection(rules: List<ReplaceRule>) {
        execute {
            appDb.replaceRuleDao.delete(*rules.toTypedArray())
        }
    }

    fun addGroup(group: String) {
        execute { changeGroup(GroupList.Replace, null, group) }
    }

    fun upGroup(oldGroup: String, newGroup: String?) {
        execute { changeGroup(GroupList.Replace, oldGroup, newGroup) }
    }

    fun delGroup(group: String) = upGroup(group, null)

}
