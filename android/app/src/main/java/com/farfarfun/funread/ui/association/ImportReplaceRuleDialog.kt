package com.farfarfun.funread.ui.association

import android.os.Bundle
import android.view.MenuItem
import androidx.appcompat.widget.Toolbar
import androidx.fragment.app.viewModels
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.ui.widget.dialog.CodeDialog
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.fromJsonObject
import com.farfarfun.funread.utils.putPrefBoolean

class ImportReplaceRuleDialog() : ImportDialog<ReplaceRule, ReplaceRule>(R.string.import_replace_rule),
    Toolbar.OnMenuItemClickListener, CodeDialog.Callback {

    constructor(source: String, finishOnDismiss: Boolean = false) : this() {
        arguments = Bundle().apply {
            putString("source", source)
            putBoolean("finishOnDismiss", finishOnDismiss)
        }
    }

    override val viewModel by viewModels<ImportReplaceRuleViewModel>()
    override fun name(item: ReplaceRule) =
        if (item.group.isNullOrBlank()) item.name else "${item.name}(${item.group})"
    override fun updated(item: ReplaceRule, local: ReplaceRule) =
        item.pattern != local.pattern || item.replacement != local.replacement ||
            item.isRegex != local.isRegex || item.scope != local.scope

    override fun initMenu() {
        binding.toolBar.setOnMenuItemClickListener(this)
        binding.toolBar.inflateMenu(R.menu.import_replace)
    }

    override fun onMenuItemClick(item: MenuItem?): Boolean {
        when (item?.itemId) {
            R.id.menu_new_group -> alertCustomGroup(item)
            R.id.menu_keep_original_name -> {
                item.isChecked = !item.isChecked
                putPrefBoolean(PreferKey.importKeepName, item.isChecked)
            }
        }
        return true
    }

    private fun alertCustomGroup(item: MenuItem) {
        editImportGroup(item, appDb.replaceRuleDao.allGroups().toList(), R.string.no) { name, append ->
            viewModel.isAddGroup = append
            viewModel.groupName = name
        }
    }

    override fun onCodeSave(code: String, requestId: String?) {
        requestId?.toInt()?.let {
            GSON.fromJsonObject<ReplaceRule>(code).getOrNull()?.let { rule ->
                viewModel.allSources[it] = rule
                refresh(it)
            }
        }
    }
}
