package com.farfarfun.funread.ui.book.source.manage

import com.farfarfun.funread.R
import androidx.core.os.bundleOf
import androidx.recyclerview.widget.ItemTouchHelper
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.ui.widget.recycler.DragSelectTouchHelper
import com.farfarfun.funread.ui.widget.recycler.ItemTouchCallback
import com.farfarfun.funread.ui.widget.recycler.VerticalDivider
import com.farfarfun.funread.utils.setEdgeEffectColor
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.model.Debug

class BookSourceActivity : BookSourceHost(), BookSourceAdapter.CallBack {
    private val adapter by lazy { BookSourceAdapter(this, this, binding.recyclerView) }
    private val itemTouchCallback by lazy { ItemTouchCallback(adapter) }
    override val sources get() = adapter.getItems()
    override val selection get() = adapter.selection

    override fun initSourceList() {
        binding.selectActionBar.setMainActionText(R.string.delete)
        binding.selectActionBar.inflateMenu(R.menu.book_source_sel)
        binding.selectActionBar.setOnMenuItemClickListener(this@BookSourceActivity)
        binding.selectActionBar.setCallBack(this@BookSourceActivity)
        binding.recyclerView.setEdgeEffectColor(primaryColor)
        binding.recyclerView.addItemDecoration(VerticalDivider(this))
        binding.recyclerView.adapter = adapter
        binding.recyclerView.recycledViewPool.setMaxRecycledViews(0, 15)
        // When this page is opened, it is in selection mode
        val dragSelectTouchHelper =
            DragSelectTouchHelper(adapter.dragSelectCallback).setSlideArea(16, 50)
        dragSelectTouchHelper.attachToRecyclerView(binding.recyclerView)
        dragSelectTouchHelper.activeSlideSelect()
        // Note: need judge selection first, so add ItemTouchHelper after it.
        ItemTouchHelper(itemTouchCallback).attachToRecyclerView(binding.recyclerView)
    }

    override fun displaySources(rows: List<BookSourcePart>) {
        adapter.showSourceHost = groupSourcesByDomain
        adapter.setItems(rows, adapter.diffItemCallback, !Debug.isChecking)
        itemTouchCallback.isCanDrag = canDrag
    }

    override fun refreshMessages(first: Int, last: Int) {
        adapter.notifyItemRangeChanged(
            if (last == 0) 0 else first,
            if (last == 0) adapter.itemCount else last + 1,
            bundleOf("checkSourceMessage" to null)
        )
    }

    override fun checkSelectedInterval() = adapter.checkSelectedInterval()

    override fun selectAll(selectAll: Boolean) {
        if (selectAll) {
            adapter.selectAll()
        } else {
            adapter.revertSelection()
        }
    }

    override fun revertSelection() {
        adapter.revertSelection()
    }

    override fun upCountView() {
        binding.selectActionBar
            .upCountView(adapter.selection.size, adapter.itemCount)
    }
}
