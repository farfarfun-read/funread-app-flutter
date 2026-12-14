package com.farfarfun.funread.ui.book.import

import android.view.View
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
    binding.recyclerView.visibility = View.GONE
    binding.selectActionBar.visibility = View.GONE
    binding.importFiles.visibility = View.VISIBLE
    val manager = host.supportFragmentManager
    return manager.findFragmentById(R.id.import_files) as? T ?: create().also {
        manager.beginTransaction().add(R.id.import_files, it).commitNow()
    }
}

abstract class BookFileRows<T> : ReaderPane("importFiles") {
    private var rows = emptyList<T>()
    private var revision = 0
    private var ready = false
    val selected = hashSetOf<T>()
    val checkableCount get() = rows.count { !folder(it) && !shelved(it) }
    override val labels = mapOf(
        "inverse" to R.string.revert_selection, "add" to R.string.add_to_bookshelf,
        "more" to R.string.more_menu
    )
    override fun settings() = with(requireContext()) {
        val light = ColorUtils.isColorLight(bottomBackground)
        mapOf(
            "folder" to drawableBytes(R.drawable.ic_folder), "book" to drawableBytes(R.drawable.ic_book_has),
            "local" to (activity is ImportBookActivity), "bottom" to bottomBackground,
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
        if (call.method == "ready") {
            ready = true
            sendRows()
            return null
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
