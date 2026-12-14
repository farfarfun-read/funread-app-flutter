package com.farfarfun.funread.ui.dict.rule

import android.view.View
import com.farfarfun.funread.R
import com.farfarfun.funread.base.RuleListPane
import com.farfarfun.funread.data.entities.DictRule
import io.flutter.plugin.common.MethodCall

class DictRuleActivity : DictRuleHost() {
    private val panel get() = supportFragmentManager.findFragmentById(R.id.dict_rule_body) as? Rules
    override val selection get() = panel?.selection.orEmpty()

    override fun initRules() {
        binding.recyclerView.visibility = View.GONE
        if (panel == null) {
            supportFragmentManager.beginTransaction().add(R.id.dict_rule_body, Rules()).commitNow()
        }
    }

    override fun displayRules(rows: List<DictRule>) {
        panel?.display(rows)
    }

    override fun selectAll(selectAll: Boolean) {
        panel?.selectAll(selectAll)
    }

    override fun revertSelection() = selectAll(false)

    class Rules : RuleListPane<DictRule>(toc = false) {
        init {
            // Present the toolbar and list together once the Flutter surface has a frame.
            requireArguments().putBoolean(ARG_SHOULD_DELAY_FIRST_ANDROID_VIEW_DRAW, true)
        }

        private val host get() = requireActivity() as DictRuleActivity
        override fun id(row: DictRule) = row.name
        override fun order(row: DictRule) = row.sortNumber
        override fun fields(row: DictRule) = mapOf(
            "name" to row.name, "enabled" to row.enabled
        )

        override fun reorder(changes: Map<DictRule, Int>) {
            host.update(*changes.map { (row, order) -> row.copy(sortNumber = order) }.toTypedArray())
        }

        override fun action(row: DictRule, call: MethodCall) {
            when (call.method) {
                "edit" -> host.edit(row)
                "delete" -> host.delete(row)
                "enable" -> host.update(row.copy(enabled = requireNotNull(call.argument<Boolean>("enabled"))))
                else -> error("Unknown rule action")
            }
        }
    }
}
