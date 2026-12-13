package com.farfarfun.funread.ui.rss.source.debug

import android.os.Bundle
import android.view.Menu
import android.view.MenuItem
import androidx.activity.viewModels
import android.view.View
import com.farfarfun.funread.ui.book.source.debug.SourceDebugActivity
import com.farfarfun.funread.R
import com.farfarfun.funread.ui.widget.dialog.TextDialog
import com.farfarfun.funread.utils.gone
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.toastOnUi


class RssSourceDebugActivity : SourceDebugActivity<RssSourceDebugModel>() {

    override val viewModel by viewModels<RssSourceDebugModel>()


    override fun onActivityCreated(savedInstanceState: Bundle?) {
        initOutput()
        initSearchView()
        viewModel.observe(::printLog)
        viewModel.initData(intent.getStringExtra("key")) {
            startDebug()
        }
    }

    override fun onCompatCreateOptionsMenu(menu: Menu): Boolean {
        menuInflater.inflate(R.menu.rss_source_debug, menu)
        return super.onCompatCreateOptionsMenu(menu)
    }

    override fun onCompatOptionsItemSelected(item: MenuItem): Boolean {
        when (item.itemId) {
            R.id.menu_list_src -> showDialogFragment(TextDialog("Html", viewModel.listSrc))
            R.id.menu_content_src -> showDialogFragment(TextDialog("Html", viewModel.contentSrc))
        }
        return super.onCompatOptionsItemSelected(item)
    }

    private fun initSearchView() {
        binding.titleBar.findViewById<View>(R.id.search_view).gone()
    }

    private fun startDebug() {
        clearLogs()
        viewModel.rssSource?.let {
            startLoading()
            viewModel.startDebug(it)
        } ?: toastOnUi(R.string.error_no_source)
    }
}
