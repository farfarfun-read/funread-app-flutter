package com.farfarfun.funread.base

import androidx.appcompat.widget.PopupMenu
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.lib.theme.getPrimaryDisabledTextColor
import com.farfarfun.funread.lib.theme.getPrimaryTextColor
import com.farfarfun.funread.utils.ColorUtils
import com.farfarfun.funread.R
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.ui.widget.SelectActionBar
import io.flutter.embedding.android.RenderMode
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.CompletableDeferred

abstract class RuleListPane<T>(
    private val toc: Boolean, private val picker: Boolean = false,
    private val batchMenu: Int = 0, private val ruleMenu: Int = 0, private val searchHint: Int = 0
) : ReaderPane("rules") {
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
    private var revision = 0L
    private val previousSelections = mutableMapOf<String, T>()
    private fun inflateActions(id: Int) =
        PopupMenu(requireContext(), requireActivity().window.decorView).apply { inflate(id) }.menu

    private val menu by lazy { inflateActions(batchMenu) }
    protected val header by lazy { inflateActions(ruleMenu) }

    private fun android.view.Menu.actions() = (0 until size()).map { getItem(it) }
        .filter { it.isVisible }.associate { it.itemId to it.title.toString() }

    private fun checkableActions() = header.actions().keys.filter { header.findItem(it).isCheckable }

    private fun checkedActions(): List<Int> {
        val sort = header.findItem(R.id.action_sort)?.subMenu
        return (checkableActions() + sort?.actions()?.keys.orEmpty()).filter { header.findItem(it).isChecked }
    }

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
        if (ruleMenu == 0) return emptyMap()
        val overflow = getString(androidx.appcompat.R.string.abc_action_menu_overflow_description)
        if (searchHint != 0) {
            val group = header.findItem(R.id.menu_group) ?: header.findItem(R.id.menu_book_group)
                ?: return mapOf(
                "hint" to getString(searchHint), "overflow" to overflow, "ruleActions" to header.actions()
            )
            val sort = header.findItem(R.id.action_sort)
            val sorting = if (sort == null) emptyMap() else mapOf(
                "sortLabel" to sort.title.toString(), "sortIcon" to requireContext().drawableBytes(R.drawable.ic_sort),
                "sortActions" to checkNotNull(sort.subMenu).actions()
            )
            return sorting + mapOf(
                "hint" to getString(searchHint), "overflow" to overflow,
                "checkable" to checkableActions(),
                "groupLabel" to group.title.toString(), "groupActions" to checkNotNull(group.subMenu).actions(),
                "ruleActions" to (header.actions() - group.itemId - R.id.action_sort)
            )
        }
        return mapOf(
            "ruleTitle" to getString(if (toc) R.string.txt_toc_rule else R.string.dict_rule),
            "overflow" to overflow, "addRule" to R.id.menu_add, "ruleActions" to header.actions()
        )
    }

    override val labels = mapOf(
        "inverse" to R.string.revert_selection, "main" to R.string.delete,
        "enable" to R.string.enable, "edit" to R.string.edit, "more" to R.string.more_menu,
        "top" to R.string.to_top, "bottom" to R.string.to_bottom
    ) + if (searchHint == 0) emptyMap() else mapOf("clear" to R.string.clear, "group" to R.string.group)

    protected fun batchSettings(): Map<String, Any> = with(requireContext()) {
        if (batchMenu == 0) return emptyMap()
        val light = ColorUtils.isColorLight(bottomBackground)
        mapOf(
            "bottom" to bottomBackground, "bottomText" to getPrimaryTextColor(light),
            "disabled" to getPrimaryDisabledTextColor(light),
            "menu" to menu.actions()
        )
    }

    override fun settings() = batchSettings() + ruleSettings() + mapOf(
        "toc" to toc,
        "picker" to picker,
        "edit" to requireContext().drawableBytes(R.drawable.ic_edit),
        "delete" to requireContext().drawableBytes(if (picker) R.drawable.ic_clear_all else R.drawable.ic_outline_delete)
    )

    private fun snapshot() = rows.map {
        mapOf("id" to id(it), "selected" to (id(it) in selected)) + fields(it)
    }

    fun display(rules: List<T>, sameEntry: ((T, T) -> Boolean)? = null) {
        if (sameEntry != null) {
            // A filter can hide checked rows temporarily. Drop removed ids only for a complete list.
            if (query.isEmpty()) selected.retainAll(rules.mapTo(hashSetOf(), ::id))
            previousSelections.keys.retainAll(selected)
            for (row in rows) if (id(row) in selected) previousSelections[id(row)] = row
            for (row in rules) {
                val key = id(row)
                val before = previousSelections.remove(key) ?: continue
                if (!sameEntry(before, row)) selected.remove(key)
            }
        }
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
        revision++
        if (!ready) return
        if (batchMenu != 0) sendBar(checked.size)
        if (full) channel.invokeMethod("rows", snapshot())
        else channel.invokeMethod("selected", checked.map(::id))
    }

    private fun sendBar(count: Int) {
        val all = count > 0 && count == rows.size
        val label = if (all) R.string.select_cancel_count else R.string.select_all_count
        channel.invokeMethod("bar", mapOf(
            "revision" to revision, "enabled" to (count > 0), "all" to all,
            "count" to getString(label, count, rows.size)
        ))
    }

    private fun batch(call: MethodCall) {
        if (batchMenu == 0 || call.argument<Number>("revision")?.toLong() != revision) return
        val host = requireActivity() as SelectActionBar.CallBack
        val count = selection.size
        when (call.argument<String>("action")) {
            "all" -> host.selectAll(count != rows.size)
            "inverse" -> if (count > 0) host.revertSelection()
            "main" -> if (count > 0) host.onClickSelectBarMainAction()
            null -> {
                if (count == 0) return
                val item = menu.findItem(requireNotNull(call.argument<Int>("item"))) ?: return
                if (item.isVisible && item.isEnabled) {
                    (host as PopupMenu.OnMenuItemClickListener).onMenuItemClick(item)
                }
            }
        }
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
                if (searchHint != 0) {
                    channel.invokeMethod("checked", checkedActions())
                    channel.invokeMethod("groups", groupNames)
                    channel.invokeMethod("filter", query)
                }
                if (batchMenu != 0) sendBar(selection.size)
                return snapshot()
            }
            "filter" -> if (searchHint != 0) {
                query = requireNotNull(call.argument<String>("query"))
                filter(query)
            }
            "ruleAction" -> {
                if (ruleMenu == 0) return null
                val item = header.findItem(requireNotNull(call.argument<Int>("item"))) ?: return null
                if (!item.isVisible || !item.isEnabled || item.hasSubMenu()) return null
                if (picker) {
                    (requireParentFragment() as androidx.appcompat.widget.Toolbar.OnMenuItemClickListener)
                        .onMenuItemClick(item)
                } else {
                    (requireActivity() as BaseActivity<*>).onCompatOptionsItemSelected(item)
                    if (item.isCheckable) channel.invokeMethod("checked", checkedActions())
                }
            }
            "back" -> if (ruleMenu != 0 && !picker) requireActivity().finish()
            "batch" -> batch(call)
            "select" -> {
                val ids = requireNotNull(call.argument<List<String>>("ids")).toSet()
                if (call.argument<Boolean>("checked") == true) {
                    for (row in rows) if (id(row) in ids) selected.add(id(row))
                } else selected.removeAll(ids)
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
                }
            }
        }
        return null
    }
}
