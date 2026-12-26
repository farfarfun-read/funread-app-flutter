package com.farfarfun.funread.ui.replace

import android.app.Application
import com.farfarfun.funread.api.GroupList
import com.farfarfun.funread.api.OrderMode
import com.farfarfun.funread.api.deleteReplacementRules
import com.farfarfun.funread.api.enableReplaceRules
import com.farfarfun.funread.api.exportReplacementRules
import com.farfarfun.funread.utils.toastOnUi
import com.farfarfun.funread.api.moveReplaceRules
import com.farfarfun.funread.api.reorderReplaceRules
import com.farfarfun.funread.base.SourceManageViewModel
import com.farfarfun.funread.data.entities.ReplaceRule

class ReplaceRuleViewModel(application: Application) : SourceManageViewModel(application, GroupList.Replace) {
    fun toTop(rule: ReplaceRule) = write { moveReplaceRules(listOf(rule), true, OrderMode.Selection) }
    fun toBottom(rule: ReplaceRule) = write { moveReplaceRules(listOf(rule), false, OrderMode.Selection) }
    fun topSelect(rules: List<ReplaceRule>) = write { moveReplaceRules(rules, true, OrderMode.ReplaceBatch) }
    fun bottomSelect(rules: List<ReplaceRule>) = write { moveReplaceRules(rules, false, OrderMode.ReplaceBatch) }

    fun upOrder(moved: Map<ReplaceRule, Int>) = write { reorderReplaceRules(moved, renumber = true) }
    fun enable(rows: List<ReplaceRule>, enabled: Boolean) = write { enableReplaceRules(rows, enabled) }
    fun reorder(changes: Map<ReplaceRule, Int>) = write { reorderReplaceRules(changes) }
    fun export(rules: List<ReplaceRule>, ready: (ByteArray) -> Unit) {
        executeLazy(context = writes) { exportReplacementRules(rules) }.onSuccess { ready(it) }
            .onError { context.toastOnUi(it.localizedMessage) }.start()
    }

    fun delSelection(rules: List<ReplaceRule>) = write { deleteReplacementRules(rules) }
}
