package com.farfarfun.funread.base

import com.farfarfun.funread.R
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.ui.widget.SelectActionBar
import io.flutter.embedding.android.RenderMode
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.CompletableDeferred

abstract class RuleListPane<T>(private val toc: Boolean, private val picker: Boolean = false) : ReaderPane("rules") {
    var rows = emptyList<T>()
        private set
    protected open val dragDirection: Int? get() = 0
    protected open val bookOrder = false
    protected val selected = mutableSetOf<String>()
    private val initialRows = CompletableDeferred<Unit>()
    protected var ready = false
        private set
    val selection get() = rows.filter { id(it) in selected }

    protected abstract fun id(row: T): String
    protected abstract fun order(row: T): Int
    protected abstract fun reorder(changes: Map<T, Int>)
    protected abstract fun fields(row: T): Map<String, Any?>
    protected abstract fun action(row: T, call: MethodCall)

    override fun getRenderMode() = RenderMode.surface
    override fun shouldAttachEngineToActivity() = !picker
    override val labels = mapOf(
        "enable" to R.string.enable, "edit" to R.string.edit, "more" to R.string.more_menu,
        "top" to R.string.to_top, "bottom" to R.string.to_bottom
    )

    override fun settings() = mapOf(
        "toc" to toc,
        "picker" to picker,
        "edit" to requireContext().drawableBytes(R.drawable.ic_edit),
        "delete" to requireContext().drawableBytes(if (picker) R.drawable.ic_clear_all else R.drawable.ic_outline_delete)
    )

    private fun snapshot() = rows.map {
        mapOf("id" to id(it), "selected" to (id(it) in selected)) + fields(it)
    }

    fun display(rules: List<T>) {
        rows = rules
        initialRows.complete(Unit)
        refresh(full = true)
    }

    fun selectInterval() {
        val first = rows.indexOfFirst { id(it) in selected }
        if (first < 0) return
        val last = rows.indexOfLast { id(it) in selected }
        for (i in first..last) selected.add(id(rows[i]))
        refresh()
    }

    fun selectAll(all: Boolean) {
        for (row in rows) {
            val key = id(row)
            if (all || !selected.remove(key)) selected.add(key)
        }
        refresh()
    }

    protected fun refresh(full: Boolean = false) {
        val checked = selection
        if (!picker) {
            requireActivity().findViewById<SelectActionBar>(R.id.select_action_bar)
                .upCountView(checked.size, rows.size)
        }
        if (!ready) return
        if (full) channel.invokeMethod("rows", snapshot())
        else channel.invokeMethod("selected", checked.map(::id))
    }

    protected open fun move(from: Int, to: Int) {
        val direction = dragDirection ?: return
        // The reading picker rewrites all serial numbers, while management preserves gaps.
        val orders = IntArray(rows.size) { if (picker) it + 1 else order(rows[it]) }
        val moved = checkNotNull(NativeCore.moveOrders(orders, from, to, direction, books = bookOrder))
        val changes = rows.mapIndexedNotNull { i, row ->
            if (!picker && orders[i] == moved[i]) null else row to moved[i]
        }.toMap()
        if (changes.isNotEmpty()) reorder(changes)
    }

    override suspend fun handle(call: MethodCall): Any? {
        when (call.method) {
            "ready" -> {
                initialRows.await()
                ready = true
                return snapshot()
            }
            "select" -> {
                val ids = requireNotNull(call.argument<List<String>>("ids"))
                if (call.argument<Boolean>("checked") == true) selected.addAll(ids)
                else selected.removeAll(ids.toSet())
                refresh()
            }
            else -> {
                val key = call.argument<String>("id")
                val index = rows.indexOfFirst { id(it) == key }
                if (index < 0) return null
                if (call.method == "move") {
                    val target = call.argument<String>("target")
                    val to = rows.indexOfFirst { id(it) == target }
                    if (to >= 0 && to != index) move(index, to)
                } else {
                    action(rows[index], call)
                    if (toc && call.method == "delete") selected.remove(key)
                }
            }
        }
        return null
    }
}
