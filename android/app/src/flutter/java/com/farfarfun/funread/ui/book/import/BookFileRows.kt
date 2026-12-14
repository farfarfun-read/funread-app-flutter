package com.farfarfun.funread.ui.book.import

import android.view.View
import androidx.fragment.app.FragmentActivity
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.databinding.ActivityImportBookBinding
import com.farfarfun.funread.utils.ConvertUtils
import io.flutter.plugin.common.MethodCall

internal inline fun <reified T : BookFileRows<*>> attachFiles(
    host: FragmentActivity, binding: ActivityImportBookBinding, create: () -> T
): T {
    binding.recyclerView.visibility = View.GONE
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
    override val labels = emptyMap<String, Int>()
    override fun settings() = mapOf(
        "folder" to requireContext().drawableBytes(R.drawable.ic_folder),
        "book" to requireContext().drawableBytes(R.drawable.ic_book_has)
    )

    protected abstract fun folder(item: T): Boolean
    protected abstract fun shelved(item: T): Boolean
    protected abstract fun fields(item: T): Map<String, Any>
    protected abstract fun open(item: T)
    protected abstract fun updateCount()
    protected open fun reimport(item: T) {}

    protected fun details(name: String, type: String, size: Long, date: Long) = mapOf(
        "name" to name, "type" to type, "size" to ConvertUtils.formatFileSize(size),
        "date" to AppConst.dateFormat.format(date)
    )

    fun setItems(items: List<T>) {
        rows = items
        revision++
        notifyDataSetChanged()
    }

    fun clearItems() = setItems(emptyList())
    fun removeSelection() = setItems(rows.filterNot { it in selected })

    fun notifyDataSetChanged() {
        updateCount()
        if (ready) sendRows()
    }

    private fun sendRows() {
        channel.invokeMethod("rows", mapOf("revision" to revision, "items" to rows.map {
            fields(it) + mapOf("folder" to folder(it), "book" to shelved(it), "checked" to (it in selected))
        }))
    }

    private fun selectionChanged() {
        updateCount()
        if (ready) channel.invokeMethod("checked", rows.indices.filter { rows[it] in selected })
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
        val item = rows.getOrNull(requireNotNull(call.argument<Int>("index"))) ?: return null
        when (call.method) {
            "hold" -> if (shelved(item)) reimport(item)
            "tap" -> if (folder(item) || shelved(item)) open(item) else {
                if (!selected.remove(item)) selected.add(item)
                selectionChanged()
            }
        }
        return null
    }
}
