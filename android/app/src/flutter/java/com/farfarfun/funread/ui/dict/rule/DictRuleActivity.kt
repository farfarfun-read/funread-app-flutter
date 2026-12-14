package com.farfarfun.funread.ui.dict.rule

import android.view.View
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.data.entities.DictRule
import com.farfarfun.funread.model.NativeCore
import io.flutter.embedding.android.RenderMode
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.CompletableDeferred

class DictRuleActivity : DictRuleHost() {
    private val panel get() = supportFragmentManager.findFragmentById(R.id.dict_rule_body) as? Rules
    private var rows = emptyList<DictRule>()
    private val initialRows = CompletableDeferred<Unit>()
    private val selected = mutableSetOf<String>()
    override val selection get() = rows.filter { it.name in selected }

    override fun initRules() {
        binding.recyclerView.visibility = View.GONE
        if (panel == null) {
            supportFragmentManager.beginTransaction().add(R.id.dict_rule_body, Rules()).commitNow()
        }
    }

    override fun displayRules(rows: List<DictRule>) {
        this.rows = rows
        initialRows.complete(Unit)
        refresh()
    }

    override fun selectAll(selectAll: Boolean) {
        if (!selectAll) return revertSelection()
        rows.mapTo(selected) { it.name }
        refresh()
    }

    override fun revertSelection() {
        for (row in rows) if (!selected.remove(row.name)) selected.add(row.name)
        refresh()
    }

    private fun refresh() {
        binding.selectActionBar.upCountView(selection.size, rows.size)
        panel?.refresh()
    }

    private fun move(from: Int, to: Int) {
        if (from < 0 || to < 0 || from == to) return
        val orders = IntArray(rows.size) { rows[it].sortNumber }
        val moved = checkNotNull(NativeCore.moveOrders(orders, from, to))
        val changes = rows.mapIndexedNotNull { index, rule ->
            if (orders[index] == moved[index]) null else rule.copy(sortNumber = moved[index])
        }
        if (changes.isNotEmpty()) update(*changes.toTypedArray())
    }

    class Rules : ReaderPane("dictRules") {
        // This opaque list has a fixed slot between two native bars.
        override fun getRenderMode() = RenderMode.surface
        override fun shouldAttachEngineToActivity() = true
        private val host get() = requireActivity() as DictRuleActivity
        private var ready = false
        override val labels = mapOf("enable" to R.string.enable, "edit" to R.string.edit)
        override fun settings() = mapOf(
            "edit" to requireContext().drawableBytes(R.drawable.ic_edit),
            "delete" to requireContext().drawableBytes(R.drawable.ic_outline_delete)
        )

        private fun snapshot() = host.rows.map {
            mapOf("name" to it.name, "enabled" to it.enabled, "selected" to (it.name in host.selected))
        }

        fun refresh() {
            if (ready) channel.invokeMethod("rows", snapshot())
        }

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "ready" -> {
                    host.initialRows.await()
                    ready = true
                    return snapshot()
                }
                "select" -> {
                    val names = requireNotNull(call.argument<List<String>>("names"))
                    if (call.argument<Boolean>("checked") == true) host.selected.addAll(names)
                    else host.selected.removeAll(names.toSet())
                    host.refresh()
                }
                else -> {
                    val name = call.argument<String>("name")
                    val row = host.rows.firstOrNull { it.name == name } ?: return null
                    when (call.method) {
                        "edit" -> host.edit(row)
                        "delete" -> host.delete(row)
                        "enable" -> host.update(row.copy(enabled = requireNotNull(call.argument<Boolean>("enabled"))))
                        "move" -> host.move(host.rows.indexOf(row),
                            host.rows.indexOfFirst { it.name == call.argument<String>("target") })
                        else -> error("Unknown dictionary rule action")
                    }
                }
            }
            return null
        }
    }
}
