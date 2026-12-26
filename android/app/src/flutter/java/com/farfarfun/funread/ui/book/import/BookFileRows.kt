package com.farfarfun.funread.ui.book.import

import androidx.appcompat.widget.PopupMenu
import androidx.fragment.app.FragmentActivity
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.databinding.ActivityImportBookBinding
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.lib.theme.getPrimaryDisabledTextColor
import com.farfarfun.funread.lib.theme.getPrimaryTextColor
import com.farfarfun.funread.ui.book.import.local.ImportBookActivity
import com.farfarfun.funread.ui.widget.SelectActionBar
import com.farfarfun.funread.utils.ColorUtils
import com.farfarfun.funread.utils.ConvertUtils
import io.flutter.plugin.common.MethodCall

internal inline fun <reified T : BookFileRows<*>> attachFiles(
    host: FragmentActivity, binding: ActivityImportBookBinding, create: () -> T
): T {
    val manager = host.supportFragmentManager
    return manager.findFragmentById(binding.root.id) as? T ?: create().also {
        manager.beginTransaction().add(R.id.import_files, it).commitNow()
    }
}

abstract class BookFileRows<T> : ReaderPane("importFiles") {
    private val host get() = requireActivity() as ImportHost<*>
    private val menu by lazy {
        PopupMenu(host, host.window.decorView).apply { inflate(host.menuResource) }.menu
    }
    private var path = ""
    private var parentEnabled = true
    private var empty = false
    private var loading = false

    fun showPath(value: String, parent: Boolean) {
        path = value
        parentEnabled = parent
        sendState()
    }

    fun showEmpty(visible: Boolean) {
        empty = visible
        sendState()
    }

    fun showLoading(active: Boolean) {
        loading = active
        sendState()
    }

    private fun sendState() {
        if (ready) channel.invokeMethod("state", mapOf(
            "path" to path, "parent" to parentEnabled, "empty" to empty,
            "loading" to loading, "sort" to host.sortItem
        ))
    }

    private fun android.view.Menu.items() = (0 until size()).map { getItem(it) }
        .filter { it.isVisible && it.isEnabled }.associate { it.itemId to it.title.toString() }

    private var rows = emptyList<T>()
    private var revision = 0
    private var ready = false
    val selected = hashSetOf<T>()
    val checkableCount get() = rows.count { !folder(it) && !shelved(it) }
    override val labels = mapOf(
        "inverse" to R.string.revert_selection, "add" to R.string.add_to_bookshelf,
        "more" to R.string.more_menu, "parent" to R.string.go_back, "clear" to R.string.clear,
        "sort" to R.string.sort, "overflow" to androidx.appcompat.R.string.abc_action_menu_overflow_description
    )
    override fun settings() = with(requireContext()) {
        val light = ColorUtils.isColorLight(bottomBackground)
        val local = host.localFiles
        val action = if (local) R.id.menu_select_folder else R.id.menu_refresh
        val sort = checkNotNull(menu.findItem(R.id.menu_sort).subMenu)
        mapOf(
            "hint" to host.searchHint, "primaryAction" to action,
            "actionLabel" to menu.findItem(action).title.toString(),
            "actionIcon" to drawableBytes(if (local) R.drawable.ic_folder_open else R.drawable.ic_refresh_black_24dp),
            "sortIcon" to drawableBytes(if (local) R.drawable.ic_sort else R.drawable.ic_baseline_sort_24),
            "sortActions" to sort.items(), "actions" to (menu.items() - action - R.id.menu_sort),
            "empty" to getString(if (local) R.string.empty_msg_import_book else R.string.empty),
            "folder" to drawableBytes(R.drawable.ic_folder), "book" to drawableBytes(R.drawable.ic_book_has),
            "local" to local, "bottom" to bottomBackground,
            "bottomText" to getPrimaryTextColor(light), "disabled" to getPrimaryDisabledTextColor(light)
        )
    }

    protected abstract fun folder(item: T): Boolean
    protected abstract fun shelved(item: T): Boolean
    protected abstract fun fields(item: T): Map<String, Any>
    protected abstract fun open(item: T)
    protected open fun reimport(item: T) {}

    protected fun details(name: String, type: String, size: Long, date: Long) = mapOf(
        "name" to name, "type" to type, "size" to ConvertUtils.formatFileSize(size),
        "date" to AppConst.dateFormat.format(date)
    )

    fun setItems(items: List<T>) {
        rows = items
        if (selected.isNotEmpty()) selected.retainAll(items.filterNot { folder(it) || shelved(it) }.toSet())
        notifyDataSetChanged()
    }

    fun clearItems() = setItems(emptyList())
    fun removeSelection(files: Set<T>) {
        selected.removeAll(files)
        setItems(rows.filterNot { it in files })
    }

    fun notifyDataSetChanged() {
        revision++
        if (ready) sendRows()
    }

    private fun selection(): Map<String, Any> {
        val total = checkableCount
        val all = selected.isNotEmpty() && selected.size >= total
        val label = if (all) R.string.select_cancel_count else R.string.select_all_count
        return mapOf(
            "revision" to revision, "all" to all, "enabled" to selected.isNotEmpty(),
            "count" to getString(label, selected.size, total)
        )
    }

    private fun sendRows() {
        channel.invokeMethod("rows", selection() + ("items" to rows.map {
            fields(it) + mapOf("folder" to folder(it), "book" to shelved(it), "checked" to (it in selected))
        }))
    }

    private fun selectionChanged() {
        revision++
        if (ready) channel.invokeMethod("checked", selection() + ("indices" to rows.indices.filter { rows[it] in selected }))
    }

    fun selectAll(all: Boolean) {
        if (all) rows.filterTo(selected) { !folder(it) && !shelved(it) } else selected.clear()
        selectionChanged()
    }

    fun revertSelection() {
        for (item in rows) {
            if (!folder(item) && !shelved(item) && !selected.remove(item)) selected.add(item)
        }
        selectionChanged()
    }

    override suspend fun handle(call: MethodCall): Any? {
        when (call.method) {
            "ready" -> {
                ready = true
                sendState()
                sendRows()
                return null
            }
            "back" -> return host.finish()
            "parent" -> {
                if (parentEnabled) host.goBackDir()
                return null
            }
            "filter" -> {
                // Reject taps on the pre-filter list while the new order is computed.
                revision++
                return host.onSearchTextChange(call.arguments as? String ?: return null)
            }
            "item" -> {
                val item = menu.findItem(call.arguments as? Int ?: return null) ?: return null
                if (item.isEnabled && item.isVisible && !item.hasSubMenu()) {
                    host.onCompatOptionsItemSelected(item)
                    sendState()
                }
                return null
            }
        }
        if (call.argument<Int>("revision") != revision) return null
        when (call.method) {
            "all" -> selectAll(requireNotNull(call.argument<Boolean>("value")))
            "inverse" -> if (selected.isNotEmpty()) revertSelection()
            "add" -> if (selected.isNotEmpty()) (activity as SelectActionBar.CallBack).onClickSelectBarMainAction()
            "delete" -> (activity as? ImportBookActivity)?.deleteSelected()
            "hold", "tap" -> {
                val item = rows.getOrNull(call.argument<Int>("index") ?: return null) ?: return null
                if (call.method == "hold") {
                    if (shelved(item)) reimport(item)
                } else if (folder(item) || shelved(item)) open(item) else {
                    if (!selected.remove(item)) selected.add(item)
                    selectionChanged()
                }
            }
        }
        return null
    }
}
