package com.farfarfun.funread.ui.dict.rule

import android.app.Application
import com.farfarfun.funread.api.enableDictRules
import com.farfarfun.funread.api.reorderDictRules
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.api.deleteDictionaryRules
import com.farfarfun.funread.data.entities.DictRule
import com.farfarfun.funread.help.DefaultData
import com.farfarfun.funread.utils.toastOnUi

class DictRuleViewModel(application: Application) : BaseViewModel(application) {


    fun enable(rows: List<DictRule>, enabled: Boolean) = update { enableDictRules(rows, enabled) }

    fun reorder(changes: Map<DictRule, Int>) = update { reorderDictRules(changes) }

    fun upSortNumber() = update { reorderDictRules(emptyMap(), renumber = true) }

    private fun update(write: () -> Unit) {
        execute {
            write()
        }.onError {
            val msg = "更新字典规则出错\n${it.localizedMessage}"
            AppLog.put(msg, it)
            context.toastOnUi(msg)
        }
    }

    fun delete(vararg dictRule: DictRule) {
        execute {
            deleteDictionaryRules(dictRule)
        }.onError {
            val msg = "删除字典规则出错\n${it.localizedMessage}"
            AppLog.put(msg, it)
            context.toastOnUi(msg)
        }
    }

    fun importDefault() {
        execute {
            DefaultData.importDefaultDictRules()
        }
    }

}