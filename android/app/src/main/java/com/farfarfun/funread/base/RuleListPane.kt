package com.farfarfun.funread.base

import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.lib.theme.getPrimaryDisabledTextColor
import com.farfarfun.funread.lib.theme.getPrimaryTextColor
import com.farfarfun.funread.utils.ColorUtils
import com.farfarfun.funread.R
import com.farfarfun.funread.ui.widget.SelectionActions
import io.flutter.embedding.android.RenderMode
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.CompletableDeferred

abstract class RuleListPane<T>(
    private val picker: Boolean = false,
    private val searchHint: Int = 0
) : ReaderPane("rules") {
    var rows = emptyList<T>()
        private set
    protected open val dragDirection: Int? get() = 0
    protected open val bookOrder = false
    protected open val renumber: ((Map<T, Int>) -> Unit)? = null
    private var listRevision = 0L
    private var firstSelectionRevision = 0L
    private val selected = mutableMapOf<String, T>()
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
    protected open val batchActions: List<Int> = emptyList()
    protected open val listActions: List<Int> = emptyList()
    protected open val groupActions = listOf(R.string.group_manage)
    protected open val sortActions: List<Int> = emptyList()
    protected open val checkable: List<Int> = emptyList()
    protected open fun checkedActions(): List<Int> = emptyList()

    private var groupNames = emptyList<String>()
    private var query = ""

    fun setGroups(names: List<String>) {
        groupNames = names.toList()
        if (ready) channel.invokeMethod("groups", groupNames)
    }

    fun setFilter(value: String) {
        query = value
        if (ready) channel.invokeMethod("filter", value)
    }

    protected open fun filter(value: String) = Unit

    protected fun ruleSettings(): Map<String, Any> {
        if (searchHint == 0) return emptyMap()
        val sorting = if (sortActions.isEmpty()) emptyMap() else mapOf(
            "sortLabel" to getString(R.string.sort), "sortIcon" to requireContext().drawableBytes(R.drawable.ic_sort),
            "sortActions" to sortActions.associateWith { getString(it) }
        )
        return sorting + mapOf(
            "hint" to getString(searchHint),
            "overflow" to getString(androidx.appcompat.R.string.abc_action_menu_overflow_description),
            "checkable" to checkable,
            "groupLabel" to getString(if (bookOrder) R.string.group else R.string.menu_action_group),
            "groupActions" to groupActions.associateWith { getString(it) },
            "ruleActions" to listActions.associateWith { getString(it) }
        )
    }

    override val labels = mapOf(
        "inverse" to R.string.revert_selection, "main" to R.string.delete,
        "enable" to R.string.enable, "edit" to R.string.edit, "more" to R.string.more_menu,
        "top" to R.string.to_top, "bottom" to R.string.to_bottom,
        "all" to R.string.select_all_count, "clearAll" to R.string.select_cancel_count
    ) + if (searchHint == 0) emptyMap() else mapOf("clear" to R.string.clear, "group" to R.string.group)

    protected fun batchSettings(): Map<String, Any> = with(requireContext()) {
        if (batchActions.isEmpty()) return emptyMap()
        val light = ColorUtils.isColorLight(bottomBackground)
        mapOf(
            "bottom" to bottomBackground, "bottomText" to getPrimaryTextColor(light),
            "disabled" to getPrimaryDisabledTextColor(light),
            "menu" to batchActions.associateWith { getString(it) }
        )
    }

    override fun settings() = batchSettings() + ruleSettings() + mapOf(
        "picker" to picker,
        "edit" to requireContext().drawableBytes(R.drawable.ic_edit),
        "delete" to requireContext().drawableBytes(if (picker) R.drawable.ic_clear_all else R.drawable.ic_outline_delete)
    )

    private fun snapshot() = mapOf(
        "revision" to listRevision, "firstSelectionRevision" to firstSelectionRevision, "direction" to dragDirection, "books" to bookOrder,
        "picker" to picker, "filtered" to (renumber != null),
        "rows" to rows.map {
            mapOf("id" to id(it), "order" to order(it), "selected" to (id(it) in selected)) + fields(it)
        }
    )

    fun display(rules: List<T>, sameEntry: ((T, T) -> Boolean)? = null) {
        if (sameEntry != null) {
            // A filter can hide checked rows temporarily. Drop removed ids only for a complete list.
            if (query.isEmpty()) selected.keys.retainAll(rules.mapTo(hashSetOf(), ::id))
            for (row in rules) {
                val key = id(row)
                val previous = selected[key] ?: continue
                if (sameEntry(previous, row)) selected[key] = row else selected.remove(key)
            }
        }
        val sameBooks = bookOrder && rows.size == rules.size &&
            rows.indices.all { id(rows[it]) == id(rules[it]) }
        rows = rules
        initialRows.complete(Unit)
        refresh(sameBooks)
    }

    fun clearSelection() {
        selected.clear()
        firstSelectionRevision = listRevision + 1
    }

    fun selectInterval() {
        if (ready) channel.invokeMethod("interval", listRevision)
    }

    protected fun refresh(sameBooks: Boolean = bookOrder) {
        listRevision++
        // A group label can change while a tap is in flight. Only selection uses stable row slots.
        if (!sameBooks) firstSelectionRevision = listRevision
        if (ready) channel.invokeMethod("rows", snapshot())
    }

    private fun batch(call: MethodCall) {
        if (batchActions.isEmpty() || call.argument<Number>("revision")?.toLong() != listRevision) return
        if (selection.isEmpty()) return
        val host = requireActivity() as SelectionActions
        when (call.argument<String>("action")) {
            "main" -> host.onClickSelectBarMainAction()
            null -> {
                val item = call.argument<Int>("item") ?: return
                if (item in batchActions) host.runBatchAction(item)
            }
        }
    }

    private fun move(call: MethodCall) {
        val direction = dragDirection ?: return
        if (call.argument<Number>("revision")?.toLong() != listRevision ||
            call.argument<Int>("direction") != direction) return
        val orders = call.argument<Map<String, Int>>("orders") ?: return
        val changes = rows.mapNotNull { row -> orders[id(row)]?.let { row to it } }.toMap()
        if (changes.size != orders.size) return
        if (call.argument<Boolean>("renumber") == true) renumber?.invoke(changes)
        else if (changes.isNotEmpty()) reorder(changes)
    }

    override suspend fun handle(call: MethodCall): Any? {
        when (call.method) {
            "ready" -> {
                initialRows.await()
                ready = true
                if (searchHint != 0) {
                    channel.invokeMethod("checked", checkedActions())
                    channel.invokeMethod("groups", groupNames)
                    channel.invokeMethod("filter", query)
                }
                return snapshot()
            }
            "filter" -> if (searchHint != 0) {
                query = requireNotNull(call.argument<String>("query"))
                filter(query)
            }
            "ruleAction" -> {
                val item = call.argument<Int>("item") ?: return null
                if (searchHint == 0 || item !in listActions && item !in groupActions && item !in sortActions) return null
                (requireActivity() as SelectionActions).runListAction(item)
                if (item in checkable || item in sortActions) channel.invokeMethod("checked", checkedActions())
            }
            "back" -> if (searchHint != 0 && !picker) requireActivity().finish()
            "move" -> move(call)
            "batch" -> batch(call)
            "select" -> {
                val revision = call.argument<Number>("revision")?.toLong() ?: return null
                if (revision !in firstSelectionRevision..listRevision) return null
                if (call.argument<Boolean>("clear") == true) selected.clear()
                for (index in requireNotNull(call.argument<IntArray>("checked"))) {
                    val row = rows.getOrNull(index) ?: continue
                    selected[id(row)] = row
                }
                for (index in requireNotNull(call.argument<IntArray>("unchecked"))) {
                    val row = rows.getOrNull(index) ?: continue
                    selected.remove(id(row))
                }
            }
            else -> {
                val key = call.argument<String>("id")
                val index = rows.indexOfFirst { id(it) == key }
                if (index >= 0) action(rows[index], call)
            }
        }
        return null
    }
}
