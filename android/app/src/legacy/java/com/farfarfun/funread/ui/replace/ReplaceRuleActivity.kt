package com.farfarfun.funread.ui.replace

import com.farfarfun.funread.R
import android.view.Menu
import android.view.SubMenu
import androidx.appcompat.widget.SearchView
import com.farfarfun.funread.lib.theme.primaryTextColor
import com.farfarfun.funread.utils.applyTint
import com.farfarfun.funread.utils.transaction
import androidx.recyclerview.widget.ItemTouchHelper
import androidx.recyclerview.widget.LinearLayoutManager
import com.farfarfun.funread.lib.theme.primaryColor
import com.farfarfun.funread.ui.widget.recycler.DragSelectTouchHelper
import com.farfarfun.funread.ui.widget.recycler.ItemTouchCallback
import com.farfarfun.funread.ui.widget.recycler.VerticalDivider
import com.farfarfun.funread.utils.setEdgeEffectColor
import com.farfarfun.funread.data.entities.ReplaceRule

class ReplaceRuleActivity : ReplaceRuleHost(), ReplaceRuleAdapter.CallBack, SearchView.OnQueryTextListener {
    private val searchView: SearchView by lazy {
        binding.titleBar.findViewById(R.id.search_view)
    }
    private var groupMenu: SubMenu? = null

    override fun onCompatCreateOptionsMenu(menu: Menu): Boolean {
        menuInflater.inflate(R.menu.replace_rule, menu)
        return super.onCompatCreateOptionsMenu(menu)
    }

    override fun onPrepareOptionsMenu(menu: Menu): Boolean {
        groupMenu = menu.findItem(R.id.menu_group)?.subMenu
        upGroupMenu()
        return super.onPrepareOptionsMenu(menu)
    }

    private fun initSearchView() {
        searchView.applyTint(primaryTextColor)
        searchView.queryHint = getString(R.string.replace_purify_search)
        searchView.setOnQueryTextListener(this)
    }

    override fun onQueryTextChange(newText: String?): Boolean {
        observeReplaceRuleData(newText)
        return false
    }

    override fun onQueryTextSubmit(query: String?): Boolean {
        return false
    }

    override fun upGroupMenu() {
        groupMenu?.transaction { menu ->
            menu.removeGroup(R.id.replace_group)
            groups.forEach {
                menu.add(R.id.replace_group, Menu.NONE, Menu.NONE, it)
            }
        }
    }

    override fun setFilter(value: String) { searchView.setQuery(value, true) }

    private val adapter by lazy { ReplaceRuleAdapter(this, this) }
    override val selection get() = adapter.selection

    override fun initRuleList() {
        initSearchView()
        binding.selectActionBar.setMainActionText(R.string.delete)
        binding.selectActionBar.inflateMenu(R.menu.replace_rule_sel)
        binding.selectActionBar.setOnMenuItemClickListener(this@ReplaceRuleActivity)
        binding.selectActionBar.setCallBack(this@ReplaceRuleActivity)
        binding.recyclerView.setEdgeEffectColor(primaryColor)
        binding.recyclerView.layoutManager = LinearLayoutManager(this)
        binding.recyclerView.adapter = adapter
        binding.recyclerView.addItemDecoration(VerticalDivider(this))
        val itemTouchCallback = ItemTouchCallback(adapter)
        itemTouchCallback.isCanDrag = true
        val dragSelectTouchHelper: DragSelectTouchHelper =
            DragSelectTouchHelper(adapter.dragSelectCallback).setSlideArea(16, 50)
        dragSelectTouchHelper.attachToRecyclerView(binding.recyclerView)
        // When this page is opened, it is in selection mode
        dragSelectTouchHelper.activeSlideSelect()

        // Note: need judge selection first, so add ItemTouchHelper after it.
        ItemTouchHelper(itemTouchCallback).attachToRecyclerView(binding.recyclerView)
    }

    override fun displayRules(rows: List<ReplaceRule>) {
        adapter.setItems(rows, adapter.diffItemCallBack)
    }

    override fun upOrder() = renumberRules(emptyMap())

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
