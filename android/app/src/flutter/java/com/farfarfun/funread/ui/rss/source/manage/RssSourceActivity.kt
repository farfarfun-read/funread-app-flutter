package com.farfarfun.funread.ui.rss.source.manage

import android.view.View
import com.farfarfun.funread.R
import com.farfarfun.funread.base.RuleListPane
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.model.filteredTieOrders
import io.flutter.plugin.common.MethodCall

class RssSourceActivity : RssSourceHost() {
    private val panel get() = supportFragmentManager.findFragmentById(R.id.rss_source_body) as? Sources
    override val selection get() = panel?.selection.orEmpty()

    override fun initSourceList() {
        binding.recyclerView.visibility = View.GONE
        if (panel == null) {
            supportFragmentManager.beginTransaction().add(R.id.rss_source_body, Sources()).commitNow()
        }
    }

    override fun displaySources(rows: List<RssSource>) {
        panel?.display(rows)
    }

    override fun selectAll(selectAll: Boolean) {
        panel?.selectAll(selectAll)
    }

    override fun revertSelection() = selectAll(false)

    override fun checkSelectedInterval() {
        panel?.selectInterval()
    }

    class Sources : RuleListPane<RssSource>(toc = false) {
        private val host get() = requireActivity() as RssSourceActivity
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
            host.update(*changes.map { (row, order) -> row.copy(customOrder = order) }.toTypedArray())
        }

        override fun action(row: RssSource, call: MethodCall) {
            when (call.method) {
                "edit" -> host.edit(row)
                "enable" -> host.update(row.copy(enabled = requireNotNull(call.argument<Boolean>("enabled"))))
                "top" -> host.toTop(row)
                "bottom" -> host.toBottom(row)
                "delete" -> {
                    host.del(row)
                    selected.remove(id(row))
                }
                else -> error("Unknown RSS source action")
            }
        }
    }
}
