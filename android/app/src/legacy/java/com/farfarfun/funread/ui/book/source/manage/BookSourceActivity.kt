package com.farfarfun.funread.ui.book.source.manage

import android.view.Menu
import android.view.SubMenu
import androidx.appcompat.widget.SearchView
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import com.farfarfun.funread.lib.theme.primaryTextColor
import com.farfarfun.funread.utils.applyTint
import com.farfarfun.funread.utils.transaction
import androidx.lifecycle.Lifecycle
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

class BookSourceActivity : BookSourceHost(), BookSourceAdapter.CallBack, SearchView.OnQueryTextListener {
    private val searchView: SearchView by lazy {
        binding.titleBar.findViewById(R.id.search_view)
    }
    private var groupMenu: SubMenu? = null
    private val groupMenuLifecycleOwner = object : LifecycleOwner {
        private val registry = LifecycleRegistry(this)
        override val lifecycle: Lifecycle get() = registry

        fun onMenuOpened() {
            registry.handleLifecycleEvent(Lifecycle.Event.ON_START)
        }

        fun onMenuClosed() {
            registry.handleLifecycleEvent(Lifecycle.Event.ON_STOP)
        }

    }

    override val groupLifecycle get() = groupMenuLifecycleOwner.lifecycle

    override fun onCompatCreateOptionsMenu(menu: Menu): Boolean {
        menuInflater.inflate(R.menu.book_source, menu)
        return super.onCompatCreateOptionsMenu(menu)
    }

    override fun onPrepareOptionsMenu(menu: Menu): Boolean {
        groupMenu = menu.findItem(R.id.menu_group).subMenu
        val sortSubMenu = menu.findItem(R.id.action_sort).subMenu!!
        sortSubMenu.findItem(R.id.menu_sort_desc).isChecked = !sortAscending
        sortSubMenu.setGroupCheckable(R.id.menu_group_sort, true, true)
        upGroupMenu()
        return super.onPrepareOptionsMenu(menu)
    }

    private fun initSearchView() {
        searchView.applyTint(primaryTextColor)
        searchView.queryHint = getString(R.string.search_book_source)
        searchView.setOnQueryTextListener(this)
    }


    override fun onMenuOpened(featureId: Int, menu: Menu): Boolean {
        if (menu === groupMenu) {
            groupMenuLifecycleOwner.onMenuOpened()
        }
        return super.onMenuOpened(featureId, menu)
    }

    override fun onPanelClosed(featureId: Int, menu: Menu) {
        super.onPanelClosed(featureId, menu)
        if (menu === groupMenu) {
            groupMenuLifecycleOwner.onMenuClosed()
        }
    }

    override fun onQueryTextChange(newText: String?): Boolean {
        newText?.let {
            upBookSource(it)
        }
        return false
    }

    override fun onQueryTextSubmit(query: String?): Boolean {
        return false
    }

    override fun upGroupMenu() {
        val current = groupMenu ?: return
        current.transaction { menu ->
            menu.removeGroup(R.id.source_group)
            groups.forEach {
                menu.add(R.id.source_group, Menu.NONE, Menu.NONE, it)
            }
        }
    }

    override fun setFilter(value: String) { searchView.setQuery(value, true) }

    private val adapter by lazy { BookSourceAdapter(this, this, binding.recyclerView) }
    private val itemTouchCallback by lazy { ItemTouchCallback(adapter) }
    override val sources get() = adapter.getItems()
    override val selection get() = adapter.selection

    override fun initSourceList() {
        initSearchView()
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
