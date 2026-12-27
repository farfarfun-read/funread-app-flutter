package com.farfarfun.funread.ui.rss.source.manage

import android.os.Bundle
import androidx.activity.viewModels
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.exportPath
import com.farfarfun.funread.base.onlineImport
import com.farfarfun.funread.base.TextPrompt
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.api.rssSourceRows
import com.farfarfun.funread.base.sourceShortcut
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.databinding.ActivityRssSourceBinding
import com.farfarfun.funread.base.confirmRemoval
import com.farfarfun.funread.ui.association.ImportRssSourceDialog
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.ui.qrcode.QrCodeResult
import com.farfarfun.funread.ui.rss.source.edit.RssSourceEditActivity
import com.farfarfun.funread.ui.widget.SelectionActions
import com.farfarfun.funread.utils.launch
import com.farfarfun.funread.utils.share
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.showHelp
import com.farfarfun.funread.utils.startActivity
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.launch

/**
 * 订阅源管理
 */
abstract class RssSourceHost : VMBaseActivity<ActivityRssSourceBinding, RssSourceViewModel>(),
    SelectionActions {

    override val binding by viewBinding(ActivityRssSourceBinding::inflate)
    override val viewModel by viewModels<RssSourceViewModel>()
    private val importRecordKey = "rssSourceRecordKey"
    protected abstract val selection: List<RssSource>
    protected abstract fun initSourceList()
    protected abstract fun displaySources(rows: List<RssSource>)
    protected abstract fun checkSelectedInterval()
    private var sourceFlowJob: Job? = null
    protected val groups = arrayListOf<String>()
    protected abstract fun setFilter(value: String)
    protected abstract fun upGroupMenu()

    private val qrCodeResult = registerForActivityResult(QrCodeResult()) {
        it ?: return@registerForActivityResult
        showDialogFragment(ImportRssSourceDialog(it))
    }
    private val importDoc = registerForActivityResult(HandleFileContract()) {
        it.uri?.let { uri ->
            showDialogFragment(ImportRssSourceDialog(uri.toString()))
        }
    }
    private val exportResult = registerForActivityResult(HandleFileContract()) {
        it.uri?.let { uri ->
            exportPath(this, uri.toString()).show(this)
        }
    }

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        initSourceList()
        initGroupFlow()
        upSourceFlow()
    }

    override fun runListAction(id: Int) {
        when (id) {
            R.string.add_rss_source -> startActivity<RssSourceEditActivity>()
            R.string.import_local -> importDoc.launch {
                mode = HandleFileContract.FILE
                allowExtensions = arrayOf("txt", "json")
            }

            R.string.import_on_line -> showImportDialog()
            R.string.import_by_qr_code -> qrCodeResult.launch()
            R.string.group_manage -> showDialogFragment<GroupManageDialog>()
            R.string.import_default_rule -> viewModel.importDefault()
            R.string.enabled, R.string.disabled, R.string.need_login, R.string.no_group -> setFilter(getString(id))
            R.string.help -> showHelp("SourceMRssHelp")
        }
    }

    override fun runBatchAction(id: Int) {
        when (id) {
            R.string.enable_selection -> viewModel.enable(selection, true)
            R.string.disable_selection -> viewModel.enable(selection, false)
            R.string.add_group -> selectionAddToGroups()
            R.string.remove_group -> selectionRemoveFromGroups()
            R.string.selection_to_top -> viewModel.topSource(*selection.toTypedArray())
            R.string.selection_to_bottom -> viewModel.bottomSource(*selection.toTypedArray())
            R.string.export_selection -> viewModel.saveToFile(selection) { file ->
                exportResult.launch {
                    mode = HandleFileContract.EXPORT
                    fileData = HandleFileContract.FileData(
                        "exportRssSource.json", file, "application/json"
                    )
                }
            }

            R.string.share_selected_source -> viewModel.saveToFile(selection) {
                share(it)
            }

            R.string.check_selected_interval -> checkSelectedInterval()
        }
    }

    private fun initGroupFlow() {
        lifecycleScope.launch {
            viewModel.groups().conflate().collect {
                groups.clear()
                groups.addAll(it)
                upGroupMenu()
            }
        }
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

    override fun onClickSelectBarMainAction() {
        delSourceDialog()
    }

    private fun delSourceDialog() {
        val targets = selection.toList()
        if (targets.isEmpty()) return
        confirmRemoval { viewModel.del(*targets.toTypedArray()) }
    }

    protected fun upSourceFlow(searchKey: String? = null) {
        sourceFlowJob?.cancel()
        sourceFlowJob = lifecycleScope.launch {
            rssSourceRows(searchKey.orEmpty(), sourceShortcut(searchKey)).catch {
                AppLog.put("订阅源管理界面更新数据出错", it)
            }.flowOn(IO).conflate().collect {
                displaySources(it)
                delay(100)
            }
        }
    }

    private fun showImportDialog() {
        onlineImport(importRecordKey) { showDialogFragment(ImportRssSourceDialog(it)) }.show(this)
    }

    fun del(source: RssSource) {
        confirmRemoval(source.sourceName) {
            viewModel.del(source)
        }
    }

    fun edit(source: RssSource) {
        startActivity<RssSourceEditActivity> {
            putExtra("sourceUrl", source.sourceUrl)
        }
    }

    fun enable(row: RssSource, enabled: Boolean) {
        viewModel.enable(listOf(row), enabled)
    }

    fun reorder(changes: Map<RssSource, Int>) {
        viewModel.reorder(changes)
    }

    fun toTop(source: RssSource) {
        viewModel.topSource(source)
    }

    fun toBottom(source: RssSource) {
        viewModel.bottomSource(source)
    }


}
