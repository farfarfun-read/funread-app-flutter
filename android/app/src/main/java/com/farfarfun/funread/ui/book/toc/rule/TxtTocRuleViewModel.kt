package com.farfarfun.funread.ui.book.toc.rule

import android.app.Application
import com.farfarfun.funread.api.enableTxtTocRules
import com.farfarfun.funread.api.reorderTxtTocRules
import com.farfarfun.funread.api.moveTocRules
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.TxtTocRule
import com.farfarfun.funread.help.DefaultData

class TxtTocRuleViewModel(app: Application) : BaseViewModel(app) {

    fun save(txtTocRule: TxtTocRule) {
        execute {
            appDb.txtTocRuleDao.insert(txtTocRule)
        }
    }

    fun del(vararg txtTocRule: TxtTocRule) {
        execute {
            appDb.txtTocRuleDao.delete(*txtTocRule)
        }
    }

    fun importDefault() {
        execute {
            DefaultData.importDefaultTocRules()
        }
    }

    fun toTop(vararg rules: TxtTocRule) = move(rules, true)
    fun toBottom(vararg sources: TxtTocRule) = move(sources, false)

    private fun move(rules: Array<out TxtTocRule>, top: Boolean) {
        execute { moveTocRules(rules, top) }
    }

    fun upOrder() {
        execute { reorderTxtTocRules(emptyMap(), renumber = true) }
    }

    fun enable(rows: List<TxtTocRule>, enabled: Boolean) {
        execute { enableTxtTocRules(rows, enabled) }
    }

    fun reorder(changes: Map<TxtTocRule, Int>) {
        execute { reorderTxtTocRules(changes) }
    }

}
