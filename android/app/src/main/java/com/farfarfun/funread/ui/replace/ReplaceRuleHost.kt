package com.farfarfun.funread.ui.replace

import android.app.Activity
import android.os.Bundle
import android.view.MenuItem
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.appcompat.widget.PopupMenu
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.exportPath
import com.farfarfun.funread.base.onlineImport
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.api.replaceRuleRows
import com.farfarfun.funread.api.sourceGroups
import com.farfarfun.funread.api.GroupList
import com.farfarfun.funread.base.sourceShortcut
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.databinding.ActivityReplaceRuleBinding
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.base.confirmRemoval
import com.farfarfun.funread.ui.association.ImportReplaceRuleDialog
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.ui.qrcode.QrCodeResult
import com.farfarfun.funread.ui.replace.edit.ReplaceEditActivity
import com.farfarfun.funread.ui.widget.SelectActionBar
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.launch
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.showHelp
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.launch

/**
 * 替换规则管理
 */
abstract class ReplaceRuleHost : VMBaseActivity<ActivityReplaceRuleBinding, ReplaceRuleViewModel>(),
    PopupMenu.OnMenuItemClickListener,
    SelectActionBar.CallBack {
    override val binding by viewBinding(ActivityReplaceRuleBinding::inflate)
    override val viewModel by viewModels<ReplaceRuleViewModel>()
    private val importRecordKey = "replaceRuleRecordKey"
    protected abstract val selection: List<ReplaceRule>
    protected abstract fun initRuleList()
    protected abstract fun displayRules(rows: List<ReplaceRule>)
    protected val groups = arrayListOf<String>()
    protected abstract fun setFilter(value: String)
    protected abstract fun upGroupMenu()

    private var replaceRuleFlowJob: Job? = null
    private var dataInit = false
    private val qrCodeResult = registerForActivityResult(QrCodeResult()) {
        it ?: return@registerForActivityResult
        showDialogFragment(ImportReplaceRuleDialog(it))
    }
    private val editActivity =
        registerForActivityResult(ActivityResultContracts.StartActivityForResult()) {
            if (it.resultCode == RESULT_OK) {
                setResult(RESULT_OK)
            }
        }
    private val importDoc = registerForActivityResult(HandleFileContract()) {
        it.uri?.let { uri ->
            showDialogFragment(ImportReplaceRuleDialog(uri.toString()))
        }
    }
    private val exportResult = registerForActivityResult(HandleFileContract()) {
        it.uri?.let { uri ->
            exportPath(this, uri.toString()).show(this)
        }
    }

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        initRuleList()
        observeReplaceRuleData()
        observeGroupData()
    }

    override fun onClickSelectBarMainAction() {
        val targets = selection.toList()
        if (targets.isEmpty()) return
        confirmRemoval { viewModel.delSelection(targets) }
    }

    protected fun observeReplaceRuleData(searchKey: String? = null) {
        dataInit = false
        replaceRuleFlowJob?.cancel()
        replaceRuleFlowJob = lifecycleScope.launch {
            replaceRuleRows(searchKey.orEmpty(), sourceShortcut(searchKey)).catch {
                AppLog.put("替换规则管理界面更新数据出错", it)
            }.flowOn(IO).conflate().collect {
                if (dataInit) {
                    setResult(Activity.RESULT_OK)
                }
                displayRules(it)
                dataInit = true
                delay(100)
            }
        }
    }

    private fun observeGroupData() {
        lifecycleScope.launch {
            sourceGroups(GroupList.Replace).collect {
                groups.clear()
                groups.addAll(it)
                upGroupMenu()
            }
        }
    }

    override fun onCompatOptionsItemSelected(item: MenuItem): Boolean {
        when (item.itemId) {
            R.id.menu_add_replace_rule ->
                editActivity.launch(ReplaceEditActivity.startIntent(this))

            R.id.menu_group_manage -> showDialogFragment<GroupManageDialog>()
            R.id.menu_del_selection -> onClickSelectBarMainAction()
            R.id.menu_import_onLine -> showImportDialog()
            R.id.menu_import_local -> importDoc.launch {
                mode = HandleFileContract.FILE
                allowExtensions = arrayOf("txt", "json")
            }

            R.id.menu_import_qr -> qrCodeResult.launch()
            R.id.menu_help -> showHelp("replaceRuleHelp")
            R.id.menu_group_null -> {
                setFilter(getString(R.string.no_group))
            }

            else -> if (item.groupId == R.id.replace_group) {
                setFilter("group:${item.title}")
            }
        }
        return super.onCompatOptionsItemSelected(item)
    }

    override fun onMenuItemClick(item: MenuItem?): Boolean {
        when (item?.itemId) {
            R.id.menu_enable_selection -> viewModel.enable(selection, true)
            R.id.menu_disable_selection -> viewModel.enable(selection, false)
            R.id.menu_top_sel -> viewModel.topSelect(selection)
            R.id.menu_bottom_sel -> viewModel.bottomSelect(selection)
            R.id.menu_export_selection -> exportResult.launch {
                mode = HandleFileContract.EXPORT
                fileData = HandleFileContract.FileData(
                    "exportReplaceRule.json",
                    GSON.toJson(selection).toByteArray(),
                    "application/json"
                )
            }
        }
        return false
    }

    private fun showImportDialog() {
        onlineImport(importRecordKey) { showDialogFragment(ImportReplaceRuleDialog(it)) }.show(this)
    }

    override fun onDestroy() {
        super.onDestroy()
        Coroutine.async { ContentProcessor.upReplaceRules() }
    }

    fun enable(row: ReplaceRule, enabled: Boolean) {
        setResult(RESULT_OK)
        viewModel.enable(listOf(row), enabled)
    }

    fun reorder(changes: Map<ReplaceRule, Int>) {
        setResult(RESULT_OK)
        viewModel.reorder(changes)
    }

    fun delete(rule: ReplaceRule) {
        confirmRemoval(rule.name) {
            setResult(RESULT_OK)
            viewModel.delete(rule)
        }
    }

    fun edit(rule: ReplaceRule) {
        setResult(RESULT_OK)
        editActivity.launch(ReplaceEditActivity.startIntent(this, rule.id))
    }

    fun toTop(rule: ReplaceRule) {
        setResult(RESULT_OK)
        viewModel.toTop(rule)
    }

    fun toBottom(rule: ReplaceRule) {
        setResult(RESULT_OK)
        viewModel.toBottom(rule)
    }

    fun renumberRules(moved: Map<ReplaceRule, Int>) {
        setResult(RESULT_OK)
        viewModel.upOrder(moved)
    }
}
