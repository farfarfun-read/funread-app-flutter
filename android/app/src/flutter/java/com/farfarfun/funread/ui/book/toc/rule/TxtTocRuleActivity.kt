package com.farfarfun.funread.ui.book.toc.rule

import android.view.View
import com.farfarfun.funread.R
import com.farfarfun.funread.base.RuleListPane
import com.farfarfun.funread.data.entities.TxtTocRule
import io.flutter.plugin.common.MethodCall

class TxtTocRuleActivity : TxtTocRuleHost() {
    private val panel get() = supportFragmentManager.findFragmentById(R.id.toc_rule_body) as? Rules
    override val selection get() = panel?.selection.orEmpty()

    override fun initView() {
        binding.recyclerView.visibility = View.GONE
        if (panel == null) {
            supportFragmentManager.beginTransaction().add(R.id.toc_rule_body, Rules()).commitNow()
        }
    }

    override fun displayRules(rows: List<TxtTocRule>) {
        panel?.display(rows)
    }

    override fun selectAll(selectAll: Boolean) {
        panel?.selectAll(selectAll)
    }

    override fun revertSelection() = selectAll(false)

    class Rules : RuleListPane<TxtTocRule>(toc = true) {
        init {
            requireArguments().putBoolean(ARG_SHOULD_DELAY_FIRST_ANDROID_VIEW_DRAW, true)
        }

        private val host get() = requireActivity() as TxtTocRuleActivity
        override fun id(row: TxtTocRule) = row.id.toString()
        override fun order(row: TxtTocRule) = row.serialNumber
        override fun fields(row: TxtTocRule) = mapOf(
            "name" to row.name, "enabled" to row.enable, "example" to row.example
        )

        override fun reorder(changes: Map<TxtTocRule, Int>) {
            host.update(*changes.map { (row, order) -> row.copy(serialNumber = order) }.toTypedArray())
        }

        override fun action(row: TxtTocRule, call: MethodCall) {
            when (call.method) {
                "edit" -> host.edit(row)
                "delete" -> host.del(row)
                "top" -> host.toTop(row)
                "bottom" -> host.toBottom(row)
                "enable" -> host.update(row.copy(enable = requireNotNull(call.argument<Boolean>("enabled"))))
                else -> error("Unknown rule action")
            }
        }
    }
}
