package com.farfarfun.funread.ui.replace.edit

import android.widget.EditText
import androidx.activity.viewModels
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.data.entities.ReplaceRule
import com.farfarfun.funread.databinding.ActivityReplaceEditBinding
import com.farfarfun.funread.ui.widget.keyboard.KeyboardToolPop
import com.farfarfun.funread.ui.widget.keyboard.installKeyboard
import com.farfarfun.funread.utils.showHelp
import com.farfarfun.funread.utils.toastOnUi
import com.farfarfun.funread.R
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding

abstract class ReplaceEditForm : VMBaseActivity<ActivityReplaceEditBinding, ReplaceEditViewModel>(),
    KeyboardToolPop.CallBack {
    override val binding by viewBinding(ActivityReplaceEditBinding::inflate)
    override val viewModel by viewModels<ReplaceEditViewModel>()
    protected abstract fun submit(rule: ReplaceRule, save: Boolean)

    protected fun initForm() {
        installKeyboard(binding.root)
        binding.ivHelp.setOnClickListener { showHelp("regexHelp") }
    }

    protected fun requestDraft(save: Boolean) {
        val original = viewModel.replaceRule ?: return
        val timeout = binding.etTimeout.text.toString().ifEmpty { "3000" }.toLongOrNull()
        if (timeout == null) {
            toastOnUi(getString(R.string.timeout_millisecond))
            return
        }
        submit(getReplaceRule(original.copy(timeoutMillisecond = timeout)), save)
    }

    protected fun upReplaceView(replaceRule: ReplaceRule) = binding.run {
        etName.setText(replaceRule.name)
        etGroup.setText(replaceRule.group)
        etReplaceRule.setText(replaceRule.pattern)
        cbUseRegex.isChecked = replaceRule.isRegex
        etReplaceTo.setText(replaceRule.replacement)
        cbScopeTitle.isChecked = replaceRule.scopeTitle
        cbScopeContent.isChecked = replaceRule.scopeContent
        etScope.setText(replaceRule.scope)
        etExcludeScope.setText(replaceRule.excludeScope)
        etTimeout.setText(replaceRule.timeoutMillisecond.toString())
    }

    private fun getReplaceRule(replaceRule: ReplaceRule): ReplaceRule = binding.run {
        replaceRule.name = etName.text.toString()
        replaceRule.group = etGroup.text.toString()
        replaceRule.pattern = etReplaceRule.text.toString()
        replaceRule.isRegex = cbUseRegex.isChecked
        replaceRule.replacement = etReplaceTo.text.toString()
        replaceRule.scopeTitle = cbScopeTitle.isChecked
        replaceRule.scopeContent = cbScopeContent.isChecked
        replaceRule.scope = etScope.text.toString()
        replaceRule.excludeScope = etExcludeScope.text.toString()
        return replaceRule
    }

    override fun sendText(text: String) {
        if (text.isBlank()) return
        val view = window?.decorView?.findFocus()
        if (view is EditText) {
            val start = view.selectionStart
            val end = view.selectionEnd
            //获取EditText的文字
            val edit = view.editableText
            if (start < 0 || start >= edit.length) {
                edit.append(text)
            } else if (start > end) {
                edit.replace(end, start, text)
            } else {
                //光标所在位置插入文字
                edit.replace(start, end, text)
            }
        }
    }

}
