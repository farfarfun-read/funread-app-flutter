package com.farfarfun.funread.ui.rss.source.manage

import com.farfarfun.funread.R
import com.farfarfun.funread.api.sameRules
import com.farfarfun.funread.base.RuleListPane
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.model.filteredTieOrders
import io.flutter.plugin.common.MethodCall

class RssSourceActivity : RssSourceHost() {
    private val panel get() = supportFragmentManager.findFragmentById(R.id.rss_source_body) as? Sources
    override val selection get() = panel?.selection.orEmpty()

    override fun initSourceList() {
        if (panel == null) {
            supportFragmentManager.beginTransaction().add(R.id.rss_source_body, Sources()).commitNow()
        }
    }

    override fun displaySources(rows: List<RssSource>) {
        panel?.display(rows, RssSource::sameRules)
    }

    override fun setFilter(value: String) {
        panel?.setFilter(value)
        upSourceFlow(value)
    }

    override fun upGroupMenu() {
        panel?.setGroups(groups)
    }

    override fun selectAll(selectAll: Boolean) {
        panel?.selectAll(selectAll)
    }

    override fun revertSelection() = selectAll(false)

    override fun checkSelectedInterval() {
        panel?.selectInterval()
    }

    class Sources : RuleListPane<RssSource>(toc = false, batchMenu = R.menu.rss_source_sel,
        ruleMenu = R.menu.rss_source, searchHint = R.string.search_rss_source) {
        private val host get() = requireActivity() as RssSourceActivity
        override fun filter(value: String) = host.upSourceFlow(value)
        override fun id(row: RssSource) = row.sourceUrl
        override fun order(row: RssSource) = row.customOrder
        override fun fields(row: RssSource) = mapOf(
            "name" to row.getDisplayNameGroup(), "enabled" to row.enabled, "manual" to true
        )

        override fun move(from: Int, to: Int) {
            val moved = filteredTieOrders(rows, from, to, ::order)
            if (moved == null) super.move(from, to) else host.viewModel.upOrder(moved)
        }

        override fun reorder(changes: Map<RssSource, Int>) {
            host.reorder(changes)
        }

        override fun action(row: RssSource, call: MethodCall) {
            when (call.method) {
                "edit" -> host.edit(row)
                "enable" -> {
                    val enabled = requireNotNull(call.argument<Boolean>("enabled"))
                    host.enable(row, enabled)
                }
                "top" -> host.toTop(row)
                "bottom" -> host.toBottom(row)
                "delete" -> host.del(row)
                else -> error("Unknown RSS source action")
            }
        }
    }
}
