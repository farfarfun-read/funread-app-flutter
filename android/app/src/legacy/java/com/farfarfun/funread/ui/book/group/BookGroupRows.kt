package com.farfarfun.funread.ui.book.group

import android.view.View
import android.view.ViewGroup
import android.widget.TextView
import androidx.appcompat.widget.Toolbar
import com.farfarfun.funread.lib.theme.accentColor
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.utils.applyTint
import androidx.recyclerview.widget.ItemTouchHelper
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.RecyclerView
import androidx.viewbinding.ViewBinding
import com.farfarfun.funread.R
import com.farfarfun.funread.base.adapter.ItemViewHolder
import com.farfarfun.funread.base.adapter.RecyclerAdapter
import com.farfarfun.funread.data.entities.BookGroup
import com.farfarfun.funread.databinding.ItemBookGroupManageBinding
import com.farfarfun.funread.databinding.ItemGroupSelectBinding
import com.farfarfun.funread.lib.theme.backgroundColor
import com.farfarfun.funread.ui.widget.recycler.ItemTouchCallback
import com.farfarfun.funread.ui.widget.recycler.VerticalDivider

class BookGroupRows(private val host: BookGroupsDialog) :
    RecyclerAdapter<BookGroup, ViewBinding>(host.requireContext()), ItemTouchCallback.Callback {
    companion object {
        fun layout(select: Boolean) = if (select) R.layout.dialog_book_group_picker else R.layout.dialog_recycler_view

        fun attach(dialog: BookGroupsDialog, view: View): BookGroupRows {
            val rows = BookGroupRows(dialog)
            view.findViewById<Toolbar>(R.id.tool_bar).apply {
                setBackgroundColor(context.primaryColor)
                setTitle(if (dialog.select) R.string.group_select else R.string.group_manage)
                inflateMenu(R.menu.book_group_manage)
                menu.applyTint(context)
                setOnMenuItemClickListener {
                    if (it.itemId == R.id.menu_add) dialog.addGroup()
                    true
                }
            }
            view.findViewById<View>(R.id.tv_cancel).setOnClickListener { dialog.cancelGroup() }
            view.findViewById<TextView>(R.id.tv_ok).apply {
                visibility = View.VISIBLE
                setTextColor(context.accentColor)
                setOnClickListener { dialog.acceptGroup(rows) }
            }
            rows.buttons(false, !dialog.select)
            view.findViewById<RecyclerView>(R.id.recycler_view).apply {
                layoutManager = LinearLayoutManager(context)
                addItemDecoration(VerticalDivider(context))
                adapter = rows
                ItemTouchHelper(ItemTouchCallback(rows).apply { isCanDrag = true }).attachToRecyclerView(this)
            }
            return rows
        }
    }

    fun buttons(add: Boolean, ok: Boolean) {
        val view = host.requireView()
        view.findViewById<Toolbar>(R.id.tool_bar).menu.findItem(R.id.menu_add).isEnabled = add
        view.findViewById<View>(R.id.tv_ok).isEnabled = ok
    }

    private var moved = false
    fun display(groups: List<BookGroup>) = setItems(groups)

    override fun getViewBinding(parent: ViewGroup): ViewBinding =
        if (host.select) ItemGroupSelectBinding.inflate(inflater, parent, false)
        else ItemBookGroupManageBinding.inflate(inflater, parent, false)

    override fun convert(holder: ItemViewHolder, binding: ViewBinding, item: BookGroup, payloads: MutableList<Any>) {
        binding.root.setBackgroundColor(context.backgroundColor)
        when (binding) {
            is ItemGroupSelectBinding -> {
                binding.cbGroup.text = item.groupName
                binding.cbGroup.isChecked = host.checked(item)
            }
            is ItemBookGroupManageBinding -> {
                binding.tvGroup.text = item.getManageName(context)
                binding.swShow.isChecked = item.show
            }
        }
    }

    override fun registerListener(holder: ItemViewHolder, binding: ViewBinding) {
        binding.root.findViewById<View>(R.id.tv_edit).setOnClickListener {
            getItem(holder.layoutPosition)?.let(host::edit)
        }
        fun toggle(value: Boolean) {
            getItem(holder.layoutPosition)?.let { host.toggle(it, value) }
        }
        when (binding) {
            is ItemGroupSelectBinding -> binding.cbGroup.setOnUserCheckedChangeListener { toggle(it) }
            is ItemBookGroupManageBinding -> binding.swShow.setOnUserCheckedChangeListener { toggle(it) }
        }
    }

    override fun swap(srcPosition: Int, targetPosition: Int): Boolean {
        swapItem(srcPosition, targetPosition)
        moved = true
        return true
    }

    override fun onClearView(recyclerView: RecyclerView, viewHolder: RecyclerView.ViewHolder) {
        if (moved) {
            host.viewModel.reorder(getItems().mapIndexed { index, group -> group to index + 1 }.toMap())
            moved = false
        }
    }
}
