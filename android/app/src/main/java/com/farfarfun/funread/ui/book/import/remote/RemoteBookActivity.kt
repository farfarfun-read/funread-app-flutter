package com.farfarfun.funread.ui.book.import.remote

import android.annotation.SuppressLint
import android.os.Bundle
import androidx.activity.addCallback
import androidx.activity.viewModels
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.base.readerConfirmation
import com.farfarfun.funread.model.remote.RemoteBook
import com.farfarfun.funread.ui.about.AppLogDialog
import com.farfarfun.funread.ui.book.import.ImportHost
import com.farfarfun.funread.ui.book.import.finishImport
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.showHelp
import kotlinx.coroutines.launch
import java.io.File

/**
 * 展示远程书籍
 */
class RemoteBookActivity : ImportHost<RemoteBookViewModel>(),
    RemoteBookAdapter.CallBack,
    ServersDialog.Callback {

    override val viewModel by viewModels<RemoteBookViewModel>()
    private lateinit var adapter: RemoteBookAdapter

    override val localFiles = false
    override val sortItem get() = if (viewModel.sortKey == RemoteBookSort.Name)
        R.string.sort_by_name else R.string.sort_by_lastUpdateTime

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        onBackPressedDispatcher.addCallback(this) {
            if (!goBackDir()) {
                finish()
            }
        }
        lifecycleScope.launch {
            if (!setBookStorage()) {
                finish()
                return@launch
            }
            initView()
            viewModel.loading.observe(this@RemoteBookActivity) { adapter.showLoading(it) }
            launch {
                viewModel.dataFlow.collect { sortedRemoteBooks ->
                    adapter.showEmpty(sortedRemoteBooks.isEmpty())
                    adapter.setItems(sortedRemoteBooks)
                }
            }
            viewModel.initData {
                upPath()
            }
        }
    }

    override fun observeLiveBus() {
        viewModel.permissionDenialLiveData.observe(this) {
            localBookTreeSelect.launch {
                title = getString(R.string.select_book_folder)
            }
        }
    }

    private fun initView() {
        adapter = RemoteBookAdapter.attach(this, binding)
        if (!LocalConfig.webDavBookHelpVersionIsLast) {
            showHelp("webDavBookHelp")
        }
    }

    private fun sortCheck(sortKey: RemoteBookSort) {
        if (viewModel.sortKey == sortKey) {
            viewModel.sortAscending = !viewModel.sortAscending
        } else {
            viewModel.sortAscending = true
            viewModel.sortKey = sortKey
        }
    }

    override fun runFileAction(id: Int) {
        when (id) {
            R.string.refresh -> reloadServer()
            R.string.server_config -> showDialogFragment<ServersDialog>()
            R.string.log -> showDialogFragment<AppLogDialog>()
            R.string.help -> showHelp("webDavBookHelp")
            R.string.sort_by_name -> {
                sortCheck(RemoteBookSort.Name)
                viewModel.refresh()
            }
            R.string.sort_by_lastUpdateTime -> {
                sortCheck(RemoteBookSort.Default)
                viewModel.refresh()
            }
        }
    }

    @SuppressLint("NotifyDataSetChanged")
    override fun onClickSelectBarMainAction() {
        val batch = adapter.selected.toHashSet()
        viewModel.addToBookshelf(batch) { completed ->
            adapter.selected.finishImport(completed)
            completed.forEach { it.isOnBookShelf = true }
            adapter.notifyDataSetChanged()
        }
    }

    override fun goBackDir(): Boolean {
        if (viewModel.dirList.isEmpty()) {
            return false
        }
        viewModel.dirList.removeLastOrNull()
        upPath()
        return true
    }

    private fun upPath() {
        var path = if (viewModel.isDefaultWebdav) {
            "books" + File.separator
        } else {
            File.separator
        }
        viewModel.dirList.forEach {
            path = path + it.filename + File.separator
        }
        adapter.showPath(path, viewModel.dirList.isNotEmpty())
        adapter.selected.clear()
        adapter.clearItems()
        viewModel.loadRemoteBookList(viewModel.dirList.lastOrNull()?.path)
    }

    override fun openDir(remoteBook: RemoteBook) {
        viewModel.dirList.add(remoteBook)
        upPath()
    }

    override fun onDialogDismiss(tag: String) = reloadServer()

    private fun reloadServer() {
        adapter.selected.clear()
        adapter.clearItems()
        adapter.showPath("", false)
        viewModel.initData {
            upPath()
        }
    }

    override fun onSearchTextChange(newText: String?) {
        viewModel.updateCallBackFlow(newText)
    }

    override fun startRead(remoteBook: RemoteBook) {
        openShelfFile(remoteBook.filename) {
            readerConfirmation(R.string.draw, getString(R.string.archive_not_found)) { yes ->
                if (yes == true) viewModel.addToBookshelf(setOf(remoteBook), replace = true) { completed ->
                    if (completed.isNotEmpty()) openShelfFile(remoteBook.filename)
                }
            }
        }
    }

    override fun addToBookShelfAgain(remoteBook: RemoteBook) {
        readerConfirmation(R.string.sure, "是否重新加入书架？", positive = R.string.yes) { yes ->
            if (yes == true) {
                viewModel.addToBookshelf(setOf(remoteBook), replace = true) {}
            }
        }
    }

}
