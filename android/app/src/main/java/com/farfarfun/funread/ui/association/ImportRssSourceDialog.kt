package com.farfarfun.funread.ui.association

import android.annotation.SuppressLint
import android.os.Bundle
import android.view.MenuItem
import androidx.appcompat.widget.Toolbar
import androidx.fragment.app.viewModels
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.RssSource
import com.farfarfun.funread.databinding.DialogCustomGroupBinding
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.dialogs.alert
import com.farfarfun.funread.ui.widget.dialog.CodeDialog
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.fromJsonObject
import com.farfarfun.funread.utils.putPrefBoolean

class ImportRssSourceDialog() : ImportDialog<RssSource, RssSource>(R.string.import_rss_source),
    Toolbar.OnMenuItemClickListener, CodeDialog.Callback {

    constructor(source: String, finishOnDismiss: Boolean = false) : this() {
        arguments = Bundle().apply {
            putString("source", source)
            putBoolean("finishOnDismiss", finishOnDismiss)
        }
    }

    override val viewModel by viewModels<ImportRssSourceViewModel>()
    override fun name(item: RssSource) = item.sourceName
    override fun updated(item: RssSource, local: RssSource) = item.lastUpdateTime > local.lastUpdateTime

    override fun initMenu() {
        binding.toolBar.setOnMenuItemClickListener(this)
        binding.toolBar.inflateMenu(R.menu.import_source)
        binding.toolBar.menu.findItem(R.id.menu_keep_original_name)?.isChecked =
            AppConfig.importKeepName
        binding.toolBar.menu.findItem(R.id.menu_keep_group)?.isChecked =
            AppConfig.importKeepGroup
        binding.toolBar.menu.findItem(R.id.menu_keep_enable)?.isChecked =
            AppConfig.importKeepEnable
        binding.toolBar.menu.findItem(R.id.menu_select_new_source)?.isVisible = false
        binding.toolBar.menu.findItem(R.id.menu_select_update_source)?.isVisible = false
    }

    @SuppressLint("InflateParams")
    override fun onMenuItemClick(item: MenuItem): Boolean {
        when (item.itemId) {
            R.id.menu_new_group -> alertCustomGroup(item)
            R.id.menu_keep_original_name -> {
                item.isChecked = !item.isChecked
                putPrefBoolean(PreferKey.importKeepName, item.isChecked)
            }

            R.id.menu_keep_group -> {
                item.isChecked = !item.isChecked
                putPrefBoolean(PreferKey.importKeepGroup, item.isChecked)
            }

            R.id.menu_keep_enable -> {
                item.isChecked = !item.isChecked
                AppConfig.importKeepEnable = item.isChecked
            }
        }
        return false
    }

    private fun alertCustomGroup(item: MenuItem) {
        alert(R.string.diy_edit_source_group) {
            val alertBinding = DialogCustomGroupBinding.inflate(layoutInflater).apply {
                val groups = appDb.rssSourceDao.allGroups()
                textInputLayout.setHint(R.string.group_name)
                editView.setFilterValues(groups.toList())
                editView.dropDownHeight = 180.dpToPx()
            }
            customView {
                alertBinding.root
            }
            okButton {
                viewModel.isAddGroup = alertBinding.swAddGroup.isChecked
                viewModel.groupName = alertBinding.editView.text?.toString()
                if (viewModel.groupName.isNullOrBlank()) {
                    item.title = getString(R.string.diy_source_group)
                } else {
                    val group = getString(R.string.diy_edit_source_group_title, viewModel.groupName)
                    if (viewModel.isAddGroup) {
                        item.title = "+$group"
                    } else {
                        item.title = group
                    }
                }
            }
            cancelButton()
        }
    }

    override fun onCodeSave(code: String, requestId: String?) {
        requestId?.toInt()?.let {
            GSON.fromJsonObject<RssSource>(code).getOrNull()?.let { source ->
                viewModel.allSources[it] = source
                refresh(it)
            }
        }
    }
}
