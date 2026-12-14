package com.farfarfun.funread.ui.book.group

import android.view.View
import com.farfarfun.funread.R
import com.farfarfun.funread.base.RuleListPane
import com.farfarfun.funread.data.entities.BookGroup
import io.flutter.plugin.common.MethodCall

class BookGroupRows : RuleListPane<BookGroup>(toc = false, picker = true) {
    companion object {
        fun attach(dialog: BookGroupsDialog, view: View): BookGroupRows {
            view.findViewById<View>(R.id.recycler_view).visibility = View.GONE
            view.findViewById<View>(R.id.flutter_list).visibility = View.VISIBLE
            val manager = dialog.childFragmentManager
            return manager.findFragmentById(R.id.flutter_list) as? BookGroupRows ?: BookGroupRows().also {
                manager.beginTransaction().add(R.id.flutter_list, it).commitNow()
            }
        }
    }

    private val host get() = requireParentFragment() as BookGroupsDialog
    override fun settings() = mapOf("picker" to true, "groupSelect" to host.select)
    override fun id(row: BookGroup) = row.groupId.toString()
    override fun order(row: BookGroup) = row.order
    override fun fields(row: BookGroup) = mapOf(
        "name" to if (host.select) row.groupName else row.getManageName(requireContext()),
        "enabled" to host.checked(row)
    )

    override fun reorder(changes: Map<BookGroup, Int>) {
        host.viewModel.upGroup(*changes.map { (group, order) -> group.copy(order = order) }.toTypedArray())
    }

    override fun action(row: BookGroup, call: MethodCall) {
        when (call.method) {
            "edit" -> host.edit(row)
            "enable" -> {
                host.toggle(row, requireNotNull(call.argument<Boolean>("enabled")))
                if (host.select) refresh(full = true)
            }
        }
    }
}
