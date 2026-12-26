package com.farfarfun.funread.ui.replace

import com.farfarfun.funread.R
import com.farfarfun.funread.api.sameContent
import com.farfarfun.funread.base.RuleListPane
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.model.filteredTieOrders
import io.flutter.plugin.common.MethodCall

class ReplaceRuleActivity : ReplaceRuleHost() {
    private val panel get() = supportFragmentManager.findFragmentById(R.id.replace_rule_body) as? Rules
    override val selection get() = panel?.selection.orEmpty()

    override fun initRuleList() {
        if (panel == null) {
            supportFragmentManager.beginTransaction().add(R.id.replace_rule_body, Rules()).commitNow()
        }
    }

    override fun displayRules(rows: List<ReplaceRule>) {
        panel?.display(rows, ReplaceRule::sameContent)
    }

    override fun setFilter(value: String) {
        panel?.setFilter(value)
        observeReplaceRuleData(value)
    }

    override fun upGroupMenu() {
        panel?.setGroups(groups)
    }

    override fun selectAll(selectAll: Boolean) {
        panel?.selectAll(selectAll)
    }

    override fun revertSelection() = selectAll(false)

    class Rules : RuleListPane<ReplaceRule>(toc = false, batchMenu = R.menu.replace_rule_sel,
        ruleMenu = R.menu.replace_rule, searchHint = R.string.replace_purify_search) {
        private val host get() = requireActivity() as ReplaceRuleActivity
        override fun filter(value: String) = host.observeReplaceRuleData(value)
        override fun id(row: ReplaceRule) = row.id.toString()
        override fun order(row: ReplaceRule) = row.order
        override fun fields(row: ReplaceRule) = mapOf(
            "name" to row.getDisplayNameGroup(), "enabled" to row.isEnabled, "manual" to true, "compact" to true
        )

        override fun move(from: Int, to: Int) {
            val moved = filteredTieOrders(rows, from, to, ::order)
            if (moved == null) super.move(from, to) else host.renumberRules(moved)
        }

        override fun reorder(changes: Map<ReplaceRule, Int>) {
            host.reorder(changes)
        }

        override fun action(row: ReplaceRule, call: MethodCall) {
            when (call.method) {
                "edit" -> host.edit(row)
                "enable" -> {
                    val enabled = requireNotNull(call.argument<Boolean>("enabled"))
                    host.enable(row, enabled)
                }
                "top" -> host.toTop(row)
                "bottom" -> host.toBottom(row)
                "delete" -> host.delete(row)
                else -> error("Unknown replacement rule action")
            }
        }
    }
}
