package com.farfarfun.funread.ui.book.toc.rule

import android.os.Bundle
import android.view.MenuItem
import android.view.View
import androidx.appcompat.widget.Toolbar
import androidx.fragment.app.viewModels
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.onlineImport
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.api.tocRules
import com.farfarfun.funread.data.entities.TxtTocRule
import com.farfarfun.funread.ui.association.ImportTxtTocRuleDialog
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.ui.qrcode.QrCodeResult
import com.farfarfun.funread.utils.launch
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.showHelp
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.launch

/**
 * txt目录规则
 */
abstract class TxtTocRulePicker : BaseDialogFragment(R.layout.dialog_toc_regex),
    Toolbar.OnMenuItemClickListener {

    private val importTocRuleKey = "tocRuleUrl"
    internal val viewModel: TxtTocRuleViewModel by viewModels()
    protected abstract fun initList()
    protected abstract fun display(rows: List<TxtTocRule>)
    protected abstract val items: List<TxtTocRule>
    var selectedId: Long? = null
    val selectedName get() = items.firstOrNull { it.id == selectedId }?.name
    private val durRegex get() = arguments?.getString("tocRegex")
    private val qrCodeResult = registerForActivityResult(QrCodeResult()) {
        it ?: return@registerForActivityResult
        showDialogFragment(ImportTxtTocRuleDialog(it))
    }
    private val importDoc = registerForActivityResult(HandleFileContract()) {
        it.uri?.let { uri ->
            showDialogFragment(ImportTxtTocRuleDialog(uri.toString()))
        }
    }

    override fun onStart() {
        super.onStart()
        setLayout(0.9f, 0.8f)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        initList()
        initData()
    }

    internal fun acceptRule() {
        val selected = items.firstOrNull { it.id == selectedId } ?: return
        (activity as? TxtTocRuleDialog.CallBack)?.onTocRegexDialogResult(selected.rule)
        dismissAllowingStateLoss()
    }

    private fun initData() {
        viewLifecycleOwner.lifecycleScope.launch {
            tocRules().catch {
                AppLog.put("TXT目录规则对话框获取数据失败\n${it.localizedMessage}", it)
                emit(emptyList())
            }.flowOn(IO).conflate().collect { tocRules ->
                if (selectedId == null) selectedId = tocRules.lastOrNull { it.rule == durRegex }?.id
                display(tocRules)
            }
        }
    }

    override fun onMenuItemClick(item: MenuItem?): Boolean {
        when (item?.itemId) {
            R.id.menu_add -> showDialogFragment(TxtTocRuleEditDialog())
            R.id.menu_import_local -> importDoc.launch {
                mode = HandleFileContract.FILE
                allowExtensions = arrayOf("txt", "json")
            }

            R.id.menu_import_onLine -> showImportDialog()
            R.id.menu_import_qr -> qrCodeResult.launch()
            R.id.menu_import_default -> viewModel.importDefault()
            R.id.menu_help -> showHelp("txtTocRuleHelp")
        }
        return false
    }

    private fun showImportDialog() {
        onlineImport(importTocRuleKey) { showDialogFragment(ImportTxtTocRuleDialog(it)) }.show(this)
    }

}
