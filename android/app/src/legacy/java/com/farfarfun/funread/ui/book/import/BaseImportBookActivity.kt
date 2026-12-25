package com.farfarfun.funread.ui.book.import

import androidx.lifecycle.ViewModel
import com.farfarfun.funread.R
import android.os.Bundle
import androidx.appcompat.widget.SearchView
import com.farfarfun.funread.lib.theme.primaryTextColor
import com.farfarfun.funread.utils.applyTint
import android.view.Menu
import androidx.core.view.isVisible
import com.farfarfun.funread.lib.theme.backgroundColor

abstract class BaseImportBookActivity<VM : ViewModel> : ImportHost<VM>() {
    private val searchView: SearchView by lazy { binding.titleBar.findViewById(R.id.search_view) }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        binding.layTop.setBackgroundColor(backgroundColor)
        if (localFiles) binding.tvEmptyMsg.setText(R.string.empty_msg_import_book)
        binding.tvGoBack.setOnClickListener { goBackDir() }
        searchView.queryHint = searchHint
        initSearchView()
    }

    override fun onCompatCreateOptionsMenu(menu: Menu): Boolean {
        menuInflater.inflate(menuResource, menu)
        return super.onCompatCreateOptionsMenu(menu)
    }

    override fun onPrepareOptionsMenu(menu: Menu): Boolean {
        menu.findItem(R.id.menu_sort)?.subMenu?.setGroupCheckable(R.id.menu_group_sort, true, true)
        menu.findItem(sortItem)?.isChecked = true
        return super.onPrepareOptionsMenu(menu)
    }

    override fun onMenuOpened(featureId: Int, menu: Menu): Boolean {
        for (id in listOf(R.id.menu_sort_name, R.id.menu_sort_size, R.id.menu_sort_time)) {
            menu.findItem(id)?.isChecked = sortItem == id
        }
        return super.onMenuOpened(featureId, menu)
    }

    protected fun showPath(path: String, parent: Boolean) {
        binding.tvPath.text = path
        binding.tvGoBack.isEnabled = parent
    }

    protected fun showEmpty(visible: Boolean) { binding.tvEmptyMsg.isVisible = visible }
    protected fun showLoading(active: Boolean) { binding.refreshProgressBar.isAutoLoading = active }
    protected fun showCount(count: Int, total: Int) { binding.selectActionBar.upCountView(count, total) }

    private fun initSearchView() {
        searchView.applyTint(primaryTextColor)
        searchView.isSubmitButtonEnabled = true
        searchView.setOnQueryTextListener(object : SearchView.OnQueryTextListener {
            override fun onQueryTextSubmit(query: String?): Boolean {
                return false
            }

            override fun onQueryTextChange(newText: String?): Boolean {
                onSearchTextChange(newText)
                return false
            }
        })
    }
}
