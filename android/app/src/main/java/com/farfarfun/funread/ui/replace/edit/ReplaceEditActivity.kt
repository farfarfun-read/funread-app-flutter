package com.farfarfun.funread.ui.replace.edit

import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.view.Menu
import android.view.MenuItem
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.lib.dialogs.SelectItem
import com.farfarfun.funread.ui.widget.keyboard.KeyboardToolPop
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.imeHeight
import com.farfarfun.funread.utils.sendToClip
import com.farfarfun.funread.utils.setOnApplyWindowInsetsListenerCompat
import com.farfarfun.funread.utils.showHelp

/**
 * 编辑替换规则
 */
class ReplaceEditActivity : ReplaceEditForm() {

    companion object {

        fun startIntent(
            context: Context,
            id: Long = -1,
            pattern: String? = null,
            isRegex: Boolean = false,
            scope: String? = null
        ): Intent {
            val intent = Intent(context, ReplaceEditActivity::class.java)
            intent.putExtra("id", id)
            intent.putExtra("pattern", pattern)
            intent.putExtra("isRegex", isRegex)
            intent.putExtra("scope", scope)
            return intent
        }

    }

    private val softKeyboardTool by lazy {
        KeyboardToolPop(this, lifecycleScope, binding.root, this)
    }

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        softKeyboardTool.attachToWindow(window)
        initView()
        viewModel.initData(intent) {
            upReplaceView(it)
        }
    }

    override fun onCompatCreateOptionsMenu(menu: Menu): Boolean {
        menuInflater.inflate(R.menu.replace_edit, menu)
        return super.onCompatCreateOptionsMenu(menu)
    }

    override fun onCompatOptionsItemSelected(item: MenuItem): Boolean {
        when (item.itemId) {
            R.id.menu_save -> requestDraft(save = true)
            R.id.menu_copy_rule -> requestDraft(save = false)
            R.id.menu_paste_rule -> viewModel.pasteRule {
                upReplaceView(it)
            }
        }
        return true
    }

    override fun onDestroy() {
        super.onDestroy()
        softKeyboardTool.dismiss()
    }

    private fun initView() {
        initForm()
        binding.root.setOnApplyWindowInsetsListenerCompat { _, windowInsets ->
            softKeyboardTool.initialPadding = windowInsets.imeHeight
            windowInsets
        }
    }

    override fun submit(rule: ReplaceRule, save: Boolean) {
        if (save) {
            viewModel.save(rule) {
                setResult(RESULT_OK)
                finish()
            }
        } else {
            sendToClip(GSON.toJson(rule))
        }
    }

    override fun helpActions(): List<SelectItem<String>> {
        return arrayListOf(
            SelectItem("正则教程", "regexHelp")
        )
    }

    override fun onHelpActionSelect(action: String) {
        when (action) {
            "regexHelp" -> showHelp("regexHelp")
        }
    }

}
