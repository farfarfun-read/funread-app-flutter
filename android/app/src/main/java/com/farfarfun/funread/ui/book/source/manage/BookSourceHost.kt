package com.farfarfun.funread.ui.book.source.manage

import com.farfarfun.funread.api.BookSourceSort
import com.farfarfun.funread.api.sortedBookSourceRows
import com.farfarfun.funread.api.sameSourceEntry

import android.os.Bundle
import android.view.MenuItem
import android.view.WindowManager
import androidx.activity.viewModels
import androidx.appcompat.widget.PopupMenu
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import com.google.android.material.snackbar.Snackbar
import com.farfarfun.funread.R
import com.farfarfun.funread.base.exportPath
import com.farfarfun.funread.base.onlineImport
import com.farfarfun.funread.base.TextPrompt
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.base.sourceShortcut
import com.farfarfun.funread.data.entities.BookSourcePart
import com.farfarfun.funread.databinding.ActivityBookSourceBinding
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.base.confirmRemoval
import com.farfarfun.funread.model.CheckSource
import com.farfarfun.funread.model.Debug
import com.farfarfun.funread.ui.association.ImportBookSourceDialog
import com.farfarfun.funread.ui.book.search.SearchActivity
import com.farfarfun.funread.ui.book.search.SearchScope
import com.farfarfun.funread.ui.book.source.debug.BookSourceDebugActivity
import com.farfarfun.funread.ui.book.source.edit.BookSourceEditActivity
import com.farfarfun.funread.ui.config.CheckSourceConfig
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.ui.qrcode.QrCodeResult
import com.farfarfun.funread.ui.widget.SelectActionBar
import com.farfarfun.funread.utils.flowWithLifecycleAndDatabaseChange
import com.farfarfun.funread.utils.flowWithLifecycleAndDatabaseChangeFirst
import com.farfarfun.funread.utils.launch
import com.farfarfun.funread.utils.observeEvent
import com.farfarfun.funread.utils.share
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.showHelp
import com.farfarfun.funread.utils.startActivity
import com.farfarfun.funread.utils.toastOnUi
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

/**
 * 书源管理界面
 */
abstract class BookSourceHost : VMBaseActivity<ActivityBookSourceBinding, BookSourceViewModel>(),
    PopupMenu.OnMenuItemClickListener,
    SelectActionBar.CallBack {
    override val binding by viewBinding(ActivityBookSourceBinding::inflate)
    override val viewModel by viewModels<BookSourceViewModel>()
    private val importRecordKey = "bookSourceRecordKey"
    protected abstract val sources: List<BookSourcePart>
    protected abstract val selection: List<BookSourcePart>
    protected abstract fun initSourceList()
    protected abstract fun displaySources(rows: List<BookSourcePart>)
    protected abstract fun refreshMessages(first: Int = 0, last: Int = 0)
    protected abstract fun checkSelectedInterval()
    private var sourceFlowJob: Job? = null
    private var checkMessageRefreshJob: Job? = null
    protected open val groupLifecycle get() = lifecycle
    protected abstract fun upGroupMenu()
    protected abstract fun setFilter(value: String)
    private var query = ""
    protected val groups = linkedSetOf<String>()
    var sort = BookSourceSort.Default
        private set
    var sortAscending = true
        private set
    private var snackBar: Snackbar? = null
    var groupSourcesByDomain = false
        private set
    val canDrag get() = sort == BookSourceSort.Default && !groupSourcesByDomain
    private var hostMap = emptyMap<String, String>()
    private val qrResult = registerForActivityResult(QrCodeResult()) {
        it ?: return@registerForActivityResult
        showDialogFragment(ImportBookSourceDialog(it))
    }
    private val importDoc = registerForActivityResult(HandleFileContract()) {
        it.uri?.let { uri ->
            showDialogFragment(ImportBookSourceDialog(uri.toString()))
        }
    }
    private val exportDir = registerForActivityResult(HandleFileContract()) {
        it.uri?.let { uri ->
            exportPath(this, uri.toString()).show(this)
        }
    }
    override fun onActivityCreated(savedInstanceState: Bundle?) {
        initSourceList()
        upBookSource()
        initLiveDataGroup()
        resumeCheckSource()
        if (!LocalConfig.bookSourcesHelpVersionIsLast) {
            showHelp("SourceMBookHelp")
        }
    }

    override fun onCompatOptionsItemSelected(item: MenuItem): Boolean {
        when (item.itemId) {
            R.id.menu_add_book_source -> startActivity<BookSourceEditActivity>()
            R.id.menu_import_qr -> qrResult.launch()
            R.id.menu_group_manage -> showDialogFragment<GroupManageDialog>()
            R.id.menu_import_local -> importDoc.launch {
                mode = HandleFileContract.FILE
                allowExtensions = arrayOf("txt", "json")
            }

            R.id.menu_import_onLine -> showImportDialog()

            R.id.menu_sort_desc -> {
                sortAscending = !sortAscending
                item.isChecked = !sortAscending
                upBookSource(query)
            }

            R.id.menu_sort_manual -> {
                item.isChecked = true
                sort = BookSourceSort.Default
                upBookSource(query)
            }

            R.id.menu_sort_auto -> {
                item.isChecked = true
                sort = BookSourceSort.Weight
                upBookSource(query)
            }

            R.id.menu_sort_name -> {
                item.isChecked = true
                sort = BookSourceSort.Name
                upBookSource(query)
            }

            R.id.menu_sort_url -> {
                item.isChecked = true
                sort = BookSourceSort.Url
                upBookSource(query)
            }

            R.id.menu_sort_time -> {
                item.isChecked = true
                sort = BookSourceSort.Update
                upBookSource(query)
            }

            R.id.menu_sort_respondTime -> {
                item.isChecked = true
                sort = BookSourceSort.Respond
                upBookSource(query)
            }

            R.id.menu_sort_enable -> {
                item.isChecked = true
                sort = BookSourceSort.Enable
                upBookSource(query)
            }

            R.id.menu_enabled_group -> {
                setFilter(getString(R.string.enabled))
            }

            R.id.menu_disabled_group -> {
                setFilter(getString(R.string.disabled))
            }

            R.id.menu_group_login -> {
                setFilter(getString(R.string.need_login))
            }

            R.id.menu_group_null -> {
                setFilter(getString(R.string.no_group))
            }

            R.id.menu_enabled_explore_group -> {
                setFilter(getString(R.string.enabled_explore))
            }

            R.id.menu_disabled_explore_group -> {
                setFilter(getString(R.string.disabled_explore))
            }

            R.id.menu_group_sources_by_domain -> {
                item.isChecked = !item.isChecked
                groupSourcesByDomain = item.isChecked
                upBookSource(query)
            }

            R.id.menu_help -> showHelp("SourceMBookHelp")
        }
        if (item.groupId == R.id.source_group) {
            setFilter("group:${item.title}")
        }
        return super.onCompatOptionsItemSelected(item)
    }

    protected fun upBookSource(searchKey: String = "") {
        query = searchKey
        sourceFlowJob?.cancel()
        sourceFlowJob = lifecycleScope.launch {
            sortedBookSourceRows(
                searchKey, sourceShortcut(searchKey), sort, sortAscending, groupSourcesByDomain
            ).flowWithLifecycleAndDatabaseChange(
                lifecycle,
                table = AppDatabase.BOOK_SOURCE_TABLE_NAME
            ).catch {
                AppLog.put("书源界面更新书源出错", it)
            }.flowOn(IO).conflate().collect { data ->
                hostMap = data.hosts
                displaySources(data.sources)
                delay(500)
            }
        }
    }

    private fun initLiveDataGroup() {
        lifecycleScope.launch {
            viewModel.groups()
                .flowWithLifecycleAndDatabaseChange(
                    lifecycle,
                    table = AppDatabase.BOOK_SOURCE_TABLE_NAME
                )
                .flowWithLifecycleAndDatabaseChangeFirst(
                    groupLifecycle,
                    table = AppDatabase.BOOK_SOURCE_TABLE_NAME
                )
                .conflate()
                .distinctUntilChanged()
                .collect {
                    groups.clear()
                    groups.addAll(it)
                    upGroupMenu()
                    delay(500)
                }
        }
    }

    override fun onClickSelectBarMainAction() {
        val targets = selection.toList()
        if (targets.isEmpty()) return
        confirmRemoval { viewModel.del(targets) }
    }

    override fun onMenuItemClick(item: MenuItem?): Boolean {
        when (item?.itemId) {
            R.id.menu_enable_selection -> viewModel.enable(true, selection)
            R.id.menu_disable_selection -> viewModel.enable(false, selection)
            R.id.menu_enable_explore -> viewModel.enableExplore(true, selection)
            R.id.menu_disable_explore -> viewModel.enableExplore(false, selection)
            R.id.menu_check_source -> checkSource()
            R.id.menu_top_sel -> viewModel.topSource(*selection.toTypedArray())
            R.id.menu_bottom_sel -> viewModel.bottomSource(*selection.toTypedArray())
            R.id.menu_add_group -> selectionAddToGroups()
            R.id.menu_remove_group -> selectionRemoveFromGroups()
            R.id.menu_export_selection -> viewModel.saveToFile(
                selection, sources.size,
                query,
                sortAscending,
                sort
            ) { file ->
                exportDir.launch {
                    mode = HandleFileContract.EXPORT
                    fileData = HandleFileContract.FileData(
                        "bookSource.json",
                        file,
                        "application/json"
                    )
                }
            }

            R.id.menu_share_source -> viewModel.saveToFile(
                selection, sources.size,
                query,
                sortAscending,
                sort
            ) {
                share(it)
            }

            R.id.menu_check_selected_interval -> checkSelectedInterval()
        }
        return true
    }

    private fun checkSource() {
        val targets = selection.toList()
        if (targets.isEmpty()) return
        TextPrompt(
            R.string.search_book_key, "search word", CheckSource.keyword,
            extra = R.string.check_source_config to { showDialogFragment<CheckSourceConfig>() }
        ) { keyword, _ ->
            val wanted = targets.associateBy { it.bookSourceUrl }
            val selectItems = sources.filter { wanted[it.bookSourceUrl]?.sameSourceEntry(it) == true }
            if (selectItems.isEmpty()) return@TextPrompt
            keepScreenOn(true)
            if (keyword.isNotEmpty()) CheckSource.keyword = keyword
            CheckSource.start(this, selectItems)
            val adapterItems = sources
            val firstItem = adapterItems.indexOf(selectItems.firstOrNull())
            val lastItem = adapterItems.indexOf(selectItems.lastOrNull())
            Debug.isChecking = firstItem >= 0 && lastItem >= 0
            startCheckMessageRefreshJob(firstItem, lastItem)
        }.show(this)
    }

    private fun resumeCheckSource() {
        if (!Debug.isChecking) {
            return
        }
        keepScreenOn(true)
        CheckSource.resume(this)
        startCheckMessageRefreshJob(0, 0)
    }

    private fun selectionAddToGroups() {
        val targets = selection.toList()
        if (targets.isEmpty()) return
        TextPrompt(R.string.add_group, getString(R.string.group_name), options = groups.toList()) { group, _ ->
            if (group.isNotEmpty()) viewModel.selectionAddToGroups(targets, group)
        }.show(this)
    }

    private fun selectionRemoveFromGroups() {
        val targets = selection.toList()
        if (targets.isEmpty()) return
        TextPrompt(R.string.remove_group, getString(R.string.group_name), options = groups.toList()) { group, _ ->
            if (group.isNotEmpty()) viewModel.selectionRemoveFromGroups(targets, group)
        }.show(this)
    }

    private fun showImportDialog() {
        onlineImport(importRecordKey) { showDialogFragment(ImportBookSourceDialog(it)) }.show(this)
    }

    override fun observeLiveBus() {
        observeEvent<String>(EventBus.CHECK_SOURCE) { msg ->
            snackBar?.setText(msg) ?: let {
                snackBar = Snackbar
                    .make(binding.root, msg, Snackbar.LENGTH_INDEFINITE)
                    .setAction(R.string.cancel) {
                        CheckSource.stop(this)
                        Debug.finishChecking()
                    }.apply { show() }
            }
        }
        observeEvent<Int>(EventBus.CHECK_SOURCE_DONE) {
            keepScreenOn(false)
            snackBar?.dismiss()
            snackBar = null
            refreshMessages()
            groups.forEach { group ->
                if (group.contains("失效") && query.isEmpty()) {
                    setFilter("失效")
                    toastOnUi("发现有失效书源，已为您自动筛选！")
                }
            }
        }
    }

    private fun startCheckMessageRefreshJob(firstItem: Int, lastItem: Int) {
        checkMessageRefreshJob?.cancel()
        checkMessageRefreshJob = lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.STARTED) {
                while (isActive) {
                    refreshMessages(firstItem, lastItem)
                    if (!Debug.isChecking) {
                        checkMessageRefreshJob?.cancel()
                    }
                    delay(300L)
                }
            }
        }
    }

    /**
     * 保持亮屏
     */
    private fun keepScreenOn(on: Boolean) {
        val isScreenOn =
            (window.attributes.flags and WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) != 0
        if (on == isScreenOn) return
        if (on) {
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
    }

    fun getSourceHost(origin: String): String = hostMap[origin] ?: "#"

    fun del(bookSource: BookSourcePart) {
        confirmRemoval(bookSource.bookSourceName) {
            viewModel.del(listOf(bookSource))
        }
    }

    fun edit(bookSource: BookSourcePart) {
        startActivity<BookSourceEditActivity> {
            putExtra("sourceUrl", bookSource.bookSourceUrl)
        }
    }

    fun upOrder(items: List<BookSourcePart>) {
        viewModel.upOrder(items)
    }

    fun enable(enable: Boolean, bookSource: BookSourcePart) {
        viewModel.enable(enable, listOf(bookSource))
    }

    fun enableExplore(enable: Boolean, bookSource: BookSourcePart) {
        viewModel.enableExplore(enable, listOf(bookSource))
    }

    fun toTop(bookSource: BookSourcePart) {
        if (sortAscending) {
            viewModel.topSource(bookSource)
        } else {
            viewModel.bottomSource(bookSource)
        }
    }

    fun toBottom(bookSource: BookSourcePart) {
        if (sortAscending) {
            viewModel.bottomSource(bookSource)
        } else {
            viewModel.topSource(bookSource)
        }
    }

    fun searchBook(bookSource: BookSourcePart) {
        startActivity<SearchActivity> {
            putExtra("searchScope", SearchScope(bookSource).toString())
        }
    }

    fun debug(bookSource: BookSourcePart) {
        startActivity<BookSourceDebugActivity> {
            putExtra("key", bookSource.bookSourceUrl)
        }
    }

    override fun finish() {
        if (query.isEmpty()) {
            super.finish()
        } else {
            setFilter("")
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        if (!Debug.isChecking) {
            Debug.debugMessageMap.clear()
        }
    }

}
