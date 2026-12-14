package com.farfarfun.funread.ui.book.group

import android.view.View
import android.view.ViewGroup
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
        fun attach(dialog: BookGroupsDialog, view: View): BookGroupRows {
            val rows = BookGroupRows(dialog)
            view.findViewById<RecyclerView>(R.id.recycler_view).apply {
                layoutManager = LinearLayoutManager(context)
                addItemDecoration(VerticalDivider(context))
                adapter = rows
                ItemTouchHelper(ItemTouchCallback(rows).apply { isCanDrag = true }).attachToRecyclerView(this)
            }
            return rows
        }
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
            getItems().forEachIndexed { index, group -> group.order = index + 1 }
            host.viewModel.upGroup(*getItems().toTypedArray())
            moved = false
        }
    }
}
