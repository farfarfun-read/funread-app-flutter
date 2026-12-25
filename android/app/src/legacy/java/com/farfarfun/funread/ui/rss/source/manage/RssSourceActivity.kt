package com.farfarfun.funread.ui.rss.source.manage

import com.farfarfun.funread.R
import android.view.Menu
import android.view.SubMenu
import androidx.appcompat.widget.SearchView
import com.farfarfun.funread.lib.theme.primaryTextColor
import com.farfarfun.funread.utils.applyTint
import com.farfarfun.funread.utils.transaction
import androidx.recyclerview.widget.ItemTouchHelper
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.ui.widget.recycler.DragSelectTouchHelper
import com.farfarfun.funread.ui.widget.recycler.ItemTouchCallback
import com.farfarfun.funread.ui.widget.recycler.VerticalDivider
import com.farfarfun.funread.utils.setEdgeEffectColor
import com.farfarfun.funread.data.entities.RssSource

class RssSourceActivity : RssSourceHost(), RssSourceAdapter.CallBack {
    private val searchView: SearchView by lazy {
        binding.titleBar.findViewById(R.id.search_view)
    }
    private var groupMenu: SubMenu? = null

    override fun onCompatCreateOptionsMenu(menu: Menu): Boolean {
        menuInflater.inflate(R.menu.rss_source, menu)
        return super.onCompatCreateOptionsMenu(menu)
    }

    override fun onPrepareOptionsMenu(menu: Menu): Boolean {
        groupMenu = menu.findItem(R.id.menu_group)?.subMenu
        upGroupMenu()
        return super.onPrepareOptionsMenu(menu)
    }

    private fun initSearchView() {
        binding.titleBar.findViewById<SearchView>(R.id.search_view).let {
            it.applyTint(primaryTextColor)
            it.onActionViewExpanded()
            it.queryHint = getString(R.string.search_rss_source)
            it.clearFocus()
            it.setOnQueryTextListener(object : SearchView.OnQueryTextListener {
                override fun onQueryTextSubmit(query: String?): Boolean {
                    return false
                }

                override fun onQueryTextChange(newText: String?): Boolean {
                    upSourceFlow(newText)
                    return false
                }
            })
        }
    }

    override fun upGroupMenu() {
        groupMenu?.transaction { menu ->
            menu.removeGroup(R.id.source_group)
            groups.forEach {
                menu.add(R.id.source_group, Menu.NONE, Menu.NONE, it)
            }
        }
    }

    override fun setFilter(value: String) { searchView.setQuery(value, true) }

    private val adapter by lazy { RssSourceAdapter(this, this) }
    override val selection get() = adapter.selection

    override fun initSourceList() {
        initSearchView()
        binding.selectActionBar.setMainActionText(R.string.delete)
        binding.selectActionBar.inflateMenu(R.menu.rss_source_sel)
        binding.selectActionBar.setOnMenuItemClickListener(this@RssSourceActivity)
        binding.selectActionBar.setCallBack(this@RssSourceActivity)
        binding.recyclerView.setEdgeEffectColor(primaryColor)
        binding.recyclerView.addItemDecoration(VerticalDivider(this))
        binding.recyclerView.adapter = adapter
        // When this page is opened, it is in selection mode
        val dragSelectTouchHelper: DragSelectTouchHelper =
            DragSelectTouchHelper(adapter.dragSelectCallback).setSlideArea(16, 50)
        dragSelectTouchHelper.attachToRecyclerView(binding.recyclerView)
        dragSelectTouchHelper.activeSlideSelect()
        // Note: need judge selection first, so add ItemTouchHelper after it.
        val itemTouchCallback = ItemTouchCallback(adapter)
        itemTouchCallback.isCanDrag = true
        ItemTouchHelper(itemTouchCallback).attachToRecyclerView(binding.recyclerView)
    }

    override fun displaySources(rows: List<RssSource>) {
        adapter.setItems(rows, adapter.diffItemCallback)
    }

    override fun checkSelectedInterval() = adapter.checkSelectedInterval()

    override fun upOrder() = viewModel.upOrder()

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
        binding.selectActionBar.upCountView(
            adapter.selection.size,
            adapter.itemCount
        )
    }
}
