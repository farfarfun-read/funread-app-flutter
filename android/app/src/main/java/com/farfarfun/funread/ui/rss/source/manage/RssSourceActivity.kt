package com.farfarfun.funread.ui.rss.source.manage

import com.farfarfun.funread.R
import com.farfarfun.funread.api.sameRules
import com.farfarfun.funread.base.RuleListPane
import com.farfarfun.funread.data.entities.RssSource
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

    override fun checkSelectedInterval() {
        panel?.selectInterval()
    }

    class Sources : RuleListPane<RssSource>(searchHint = R.string.search_rss_source) {
        override val batchActions = listOf(
            R.string.enable_selection, R.string.disable_selection, R.string.add_group, R.string.remove_group,
            R.string.selection_to_top, R.string.selection_to_bottom, R.string.export_selection,
            R.string.share_selected_source, R.string.check_selected_interval
        )
        override val groupActions = super.groupActions + listOf(
            R.string.enabled, R.string.disabled, R.string.need_login, R.string.no_group)
        override val listActions = listOf(R.string.add_rss_source, R.string.import_local, R.string.import_on_line,
            R.string.import_by_qr_code, R.string.import_default_rule, R.string.help)

        private val host get() = requireActivity() as RssSourceActivity
        override fun filter(value: String) = host.upSourceFlow(value)
        override fun id(row: RssSource) = row.sourceUrl
        override fun order(row: RssSource) = row.customOrder
        override fun fields(row: RssSource) = mapOf(
            "name" to row.getDisplayNameGroup(), "enabled" to row.enabled, "manual" to true
        )

        override val renumber: (Map<RssSource, Int>) -> Unit = { host.viewModel.upOrder(it) }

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
