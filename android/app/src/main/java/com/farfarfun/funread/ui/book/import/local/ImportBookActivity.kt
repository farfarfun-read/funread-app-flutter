package com.farfarfun.funread.ui.book.import.local

import android.annotation.SuppressLint
import android.net.Uri
import android.os.Bundle
import android.view.MenuItem
import androidx.activity.addCallback
import androidx.activity.viewModels
import androidx.appcompat.widget.PopupMenu
import androidx.core.net.toUri
import androidx.documentfile.provider.DocumentFile
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.api.SourceRequests
import com.farfarfun.funread.base.TextPrompt
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.permission.Permissions
import com.farfarfun.funread.lib.permission.PermissionsCompat
import com.farfarfun.funread.ui.book.import.BaseImportBookActivity
import com.farfarfun.funread.ui.book.import.finishImport
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.ui.widget.SelectActionBar
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.isContentScheme
import com.farfarfun.funread.utils.isUri
import com.farfarfun.funread.utils.launch
import com.farfarfun.funread.utils.putPrefInt
import kotlinx.coroutines.launch
import java.io.File

/**
 * 导入本地书籍界面
 */
class ImportBookActivity : BaseImportBookActivity<ImportBookViewModel>(),
    PopupMenu.OnMenuItemClickListener,
    ImportBookAdapter.CallBack,
    SelectActionBar.CallBack {

    override val viewModel by viewModels<ImportBookViewModel>()
    private lateinit var adapter: ImportBookAdapter
    private val rootRequest = SourceRequests()
    private var rootRevision = 0

    private val selectFolder = registerForActivityResult(HandleFileContract()) {
        it.uri?.let { uri ->
            AppConfig.importBookPath = uri.toString()
            initRootDoc(true)
        }
    }

    override val localFiles = true
    override val sortItem get() = when (viewModel.sort) {
        1 -> R.id.menu_sort_size
        2 -> R.id.menu_sort_time
        else -> R.id.menu_sort_name
    }

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        onBackPressedDispatcher.addCallback(this) {
            if (!goBackDir()) {
                finish()
            }
        }
        lifecycleScope.launch {
            initView()
            if (setBookStorage() && AppConfig.importBookPath.isNullOrBlank()) {
                AppConfig.importBookPath = AppConfig.defaultBookTreeUri
            }
            initData()
        }
    }

    override fun onCompatOptionsItemSelected(item: MenuItem): Boolean {
        when (item.itemId) {
            R.id.menu_select_folder -> selectFolder.launch()
            R.id.menu_scan_folder -> scanFolder()
            R.id.menu_import_file_name -> alertImportFileName()
            R.id.menu_sort_name -> upSort(0)
            R.id.menu_sort_size -> upSort(1)
            R.id.menu_sort_time -> upSort(2)
        }
        return super.onCompatOptionsItemSelected(item)
    }

    override fun onMenuItemClick(item: MenuItem?): Boolean {
        when (item?.itemId) {
            R.id.menu_del_selection -> deleteSelected()
        }
        return false
    }

    internal fun deleteSelected() {
        val files = adapter.selected.toHashSet()
        if (files.isEmpty()) return
        viewModel.deleteDoc(files, adapter::removeSelection)
    }

    override fun selectAll(selectAll: Boolean) {
        adapter.selectAll(selectAll)
    }

    override fun revertSelection() {
        adapter.revertSelection()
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

    private fun initView() {
        adapter = ImportBookAdapter.attach(this, binding)
    }

    private fun initData() {
        viewModel.loading.observe(this) { showLoading(it) }
        lifecycleScope.launch {
            viewModel.dataFlow.collect { docs -> adapter.setItems(docs) }
        }
        initRootDoc()
    }

    private fun initRootDoc(changedFolder: Boolean = false) {
        rootRevision++
        rootRequest.cancel()
        if (changedFolder) {
            viewModel.clearFolder()
            adapter.selected.clear()
            adapter.clearItems()
            showPath("", false)
        }
        if (viewModel.rootDoc != null && !changedFolder) {
            upPath()
        } else {
            val lastPath = AppConfig.importBookPath
            if (lastPath.isNullOrBlank()) {
                showEmpty(true)
                selectFolder.launch()
            } else {
                val rootUri = if (lastPath.isUri()) {
                    lastPath.toUri()
                } else {
                    Uri.fromFile(File(lastPath))
                }
                when {
                    rootUri.isContentScheme() -> initRootPath(rootUri)
                    else -> initRootPath(rootUri.path!!)
                }
            }
        }
    }

    private fun initRootPath(rootUri: Uri) {
        rootRequest.start(lifecycleScope, {
            val doc = checkNotNull(DocumentFile.fromTreeUri(this, rootUri))
            FileDoc.fromDocumentFile(doc).also { check(it.isDir && it.name.isNotEmpty()) }
        }) { result ->
            result.onSuccess {
                viewModel.rootDoc = it
                upPath()
            }.onFailure {
                showEmpty(true)
                selectFolder.launch()
            }
        }
    }

    private fun initRootPath(path: String) {
        val revision = rootRevision
        showEmpty(true)
        PermissionsCompat.Builder()
            .addPermissions(*Permissions.Group.STORAGE)
            .rationale(R.string.tip_perm_request_storage)
            .onGranted {
                if (revision != rootRevision || isFinishing || isDestroyed) return@onGranted
                kotlin.runCatching {
                    val file = File(path)
                    if (!file.isDirectory) {
                        showEmpty(true)
                        selectFolder.launch()
                    } else {
                        viewModel.subDocs.clear()
                        viewModel.rootDoc = FileDoc.fromFile(file)
                        upPath()
                    }
                }.onFailure {
                    showEmpty(true)
                    selectFolder.launch()
                }
            }
            .request()
    }

    private fun upSort(sort: Int) {
        viewModel.sort = sort
        putPrefInt(PreferKey.localBookImportSort, sort)
        viewModel.refresh()
    }

    @Synchronized
    private fun upPath() {
        viewModel.rootDoc?.let {
            upDocs(it)
        }
    }

    private fun upDocs(rootDoc: FileDoc) {
        showEmpty(false)
        var path = rootDoc.name + File.separator
        var lastDoc = rootDoc
        for (doc in viewModel.subDocs) {
            lastDoc = doc
            path = path + doc.name + File.separator
        }
        showPath(path, viewModel.subDocs.isNotEmpty())
        adapter.selected.clear()
        adapter.clearItems()
        viewModel.loadDoc(lastDoc)
    }

    /**
     * 扫描当前文件夹及所有子文件夹
     */
    private fun scanFolder() {
        viewModel.rootDoc?.let { doc ->
            adapter.selected.clear()
            adapter.clearItems()
            val lastDoc = viewModel.subDocs.lastOrNull() ?: doc
            viewModel.loadDoc(lastDoc, scan = true)
        }
    }

    private fun alertImportFileName() {
        TextPrompt(
            R.string.import_file_name, "js", AppConfig.bookImportFileName.orEmpty(),
            message = "使用js处理文件名变量src，将书名作者分别赋值到变量name author"
        ) { script, _ -> AppConfig.bookImportFileName = script }.show(this)
    }

    @Synchronized
    override fun nextDoc(fileDoc: FileDoc) {
        viewModel.subDocs.add(fileDoc)
        upPath()
    }

    @Synchronized
    override fun goBackDir(): Boolean {
        return if (viewModel.subDocs.isNotEmpty()) {
            viewModel.subDocs.removeAt(viewModel.subDocs.lastIndex)
            upPath()
            true
        } else {
            false
        }
    }

    override fun onSearchTextChange(newText: String?) {
        viewModel.updateCallBackFlow(newText)
    }

    override fun upCountView() {
        showCount(adapter.selected.size, adapter.checkableCount)
    }

    override fun startRead(fileDoc: FileDoc) = openShelfFile(fileDoc.name, fileDoc)
}
