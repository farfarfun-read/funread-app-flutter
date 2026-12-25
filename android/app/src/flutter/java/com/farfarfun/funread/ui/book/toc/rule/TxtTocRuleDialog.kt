package com.farfarfun.funread.ui.book.toc.rule

import android.os.Bundle
import com.farfarfun.funread.R
import com.farfarfun.funread.data.entities.TxtTocRule
import com.farfarfun.funread.lib.dialogs.alert
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.base.RuleListPane
import io.flutter.plugin.common.MethodCall

class TxtTocRuleDialog() : TxtTocRulePicker() {
    constructor(tocRegex: String?) : this() {
        arguments = Bundle().apply {
            putString("tocRegex", tocRegex)
        }
    }

    private val panel get() = childFragmentManager.findFragmentById(R.id.toc_picker_body) as? Rules
    override var items = emptyList<TxtTocRule>()
        private set

    override fun initList() {
        if (panel == null) {
            childFragmentManager.beginTransaction().add(R.id.toc_picker_body, Rules()).commitNow()
        }
    }

    override fun display(rows: List<TxtTocRule>) {
        items = rows
        panel?.display(rows)
    }

    class Rules : RuleListPane<TxtTocRule>(toc = true, picker = true, ruleMenu = R.menu.txt_toc_rule) {
        private val host get() = requireParentFragment() as TxtTocRuleDialog
        override fun id(row: TxtTocRule) = row.id.toString()
        override fun order(row: TxtTocRule) = row.serialNumber
        override fun fields(row: TxtTocRule) = mapOf(
            "name" to row.name, "enabled" to row.enable, "example" to row.example,
            "selected" to (row.id == host.selectedId)
        )

        override fun reorder(changes: Map<TxtTocRule, Int>) {
            host.viewModel.reorder(changes)
        }

        override suspend fun handle(call: MethodCall): Any? = when (call.method) {
            "acceptRule" -> host.acceptRule()
            "cancelRule" -> host.dismissAllowingStateLoss()
            else -> super.handle(call)
        }

        override fun action(row: TxtTocRule, call: MethodCall) {
            when (call.method) {
                "choose" -> {
                    host.selectedId = row.id
                    display(host.items)
                }
                "edit" -> host.showDialogFragment(TxtTocRuleEditDialog(row.id))
                "delete" -> requireContext().alert(R.string.draw) {
                    setMessage(getString(R.string.sure_del) + "\n" + row.name)
                    noButton()
                    yesButton { host.viewModel.del(row) }
                }
                "enable" -> {
                    val enabled = requireNotNull(call.argument<Boolean>("enabled"))
                    host.viewModel.enable(listOf(row), enabled)
                }
                else -> error("Unknown picker action")
            }
        }
    }

    interface CallBack {
        fun onTocRegexDialogResult(tocRegex: String) {}
    }

}
