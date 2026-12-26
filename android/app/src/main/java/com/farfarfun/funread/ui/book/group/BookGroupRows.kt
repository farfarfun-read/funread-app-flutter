package com.farfarfun.funread.ui.book.group

import android.view.View
import com.farfarfun.funread.R
import com.farfarfun.funread.base.RuleListPane
import com.farfarfun.funread.data.entities.BookGroup
import io.flutter.plugin.common.MethodCall

class BookGroupRows : RuleListPane<BookGroup>(toc = false, picker = true) {
    companion object {
        fun layout(select: Boolean) = R.layout.dialog_book_group_picker

        fun attach(dialog: BookGroupsDialog, view: View): BookGroupRows {
            val manager = dialog.childFragmentManager
            return manager.findFragmentById(view.id) as? BookGroupRows ?: BookGroupRows().also {
                manager.beginTransaction().add(view.id, it).commitNow()
            }
        }
    }

    private val host get() = requireParentFragment() as BookGroupsDialog
    private var buttons = listOf(false, false)

    override fun settings() = mapOf(
        "picker" to true, "groupSelect" to host.select,
        "ruleTitle" to getString(if (host.select) R.string.group_select else R.string.group_manage),
        "addRule" to R.id.menu_add, "ruleActions" to mapOf(R.id.menu_add to getString(R.string.add_group))
    )

    fun buttons(add: Boolean, ok: Boolean) {
        buttons = listOf(add, ok)
        if (ready) channel.invokeMethod("groupButtons", buttons)
    }

    override suspend fun handle(call: MethodCall): Any? = when (call.method) {
        "ready" -> super.handle(call).also { channel.invokeMethod("groupButtons", buttons) }
        "ruleAction" -> if (call.argument<Int>("item") == R.id.menu_add) host.addGroup() else null
        "cancelRule" -> host.cancelGroup()
        "acceptRule" -> host.acceptGroup(this)
        else -> super.handle(call)
    }

    override fun id(row: BookGroup) = row.groupId.toString()
    override fun order(row: BookGroup) = row.order
    override fun fields(row: BookGroup) = mapOf(
        "name" to if (host.select) row.groupName else row.getManageName(requireContext()),
        "enabled" to host.checked(row)
    )

    override fun reorder(changes: Map<BookGroup, Int>) {
        host.viewModel.reorder(changes)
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
