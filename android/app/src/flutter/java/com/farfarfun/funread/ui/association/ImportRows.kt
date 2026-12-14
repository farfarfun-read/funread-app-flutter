package com.farfarfun.funread.ui.association

import android.view.View
import androidx.core.view.updateLayoutParams
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.databinding.ItemSourceImportBinding
import io.flutter.plugin.common.MethodCall

class ImportRows : ReaderPane("importRows") {
    companion object {
        fun attach(dialog: ImportDialog<*, *>): ImportRows {
            dialog.binding.recyclerView.visibility = View.GONE
            val manager = dialog.childFragmentManager
            return manager.findFragmentById(R.id.import_preview) as? ImportRows ?: ImportRows().also {
                manager.beginTransaction().add(R.id.import_preview, it).commitNow()
            }
        }
    }

    private val host get() = requireParentFragment() as ImportDialog<*, *>
    private val rowHeight by lazy {
        // Match the native checkbox, font scale and padding in a wrap-content dialog.
        val sample = ItemSourceImportBinding.inflate(layoutInflater)
        sample.cbSourceName.text = "书"
        sample.tvSourceState.text = "新增"
        sample.root.measure(0, 0)
        sample.root.measuredHeight
    }
    private var ready = false
    private var count = 0
    override fun shouldAttachEngineToActivity() = false
    override val labels = mapOf("open" to R.string.open)
    override fun settings() = mapOf("extent" to rowHeight / resources.displayMetrics.density)

    private fun row(index: Int): List<Any> {
        val (name, state) = host.label(index)
        return listOf(name, state, host.selected[index])
    }

    fun refresh(index: Int?) {
        count = host.selected.size
        if (index == null && count > 0) {
            val frame = host.binding.importPreview
            frame.visibility = View.VISIBLE
            (frame.parent as View).updateLayoutParams {
                height = (rowHeight.toLong() * count).coerceAtMost(resources.displayMetrics.heightPixels.toLong()).toInt()
            }
        }
        if (!ready) return
        if (index == null) channel.invokeMethod("rows", List(count, ::row))
        else channel.invokeMethod("row", listOf(index, row(index)))
    }

    override suspend fun handle(call: MethodCall): Any? {
        if (call.method == "ready") {
            ready = true
            return List(count, ::row)
        }
        val index = call.arguments as? Int ?: return null
        if (index !in 0 until count) return null
        when (call.method) {
            "toggle" -> host.toggle(index)
            "open" -> host.open(index)
        }
        return null
    }
}
