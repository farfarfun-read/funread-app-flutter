package com.farfarfun.funread.ui.book.manage

import com.farfarfun.funread.R
import com.farfarfun.funread.base.RuleListPane
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.databinding.DialogSourcePickerBinding
import io.flutter.plugin.common.MethodCall

class SourcePickerRows : RuleListPane<BookSourcePart>(toc = false, picker = true,
    ruleMenu = R.menu.source_picker, searchHint = R.string.search_book_source) {
    companion object {
        fun attach(dialog: SourcePickerDialog, binding: DialogSourcePickerBinding): SourcePickerRows {
            val manager = dialog.childFragmentManager
            return manager.findFragmentById(binding.root.id) as? SourcePickerRows ?: SourcePickerRows().also {
                manager.beginTransaction().add(R.id.picker_rows, it).commitNow()
            }
        }
    }

    override val dragDirection: Int? = null
    override fun settings() = ruleSettings() + mapOf("picker" to true, "sourcePicker" to true)
    override fun filter(value: String) = (requireParentFragment() as SourcePickerDialog).initData(value)
    override fun id(row: BookSourcePart) = row.bookSourceUrl
    override fun order(row: BookSourcePart) = row.customOrder
    override fun reorder(changes: Map<BookSourcePart, Int>) = Unit
    override fun fields(row: BookSourcePart) = mapOf("name" to row.getDisPlayNameGroup())
    fun setItems(items: List<BookSourcePart>) = display(items)

    override fun action(row: BookSourcePart, call: MethodCall) {
        if (call.method == "choose") (requireParentFragment() as SourcePickerDialog).choose(row)
    }
}
