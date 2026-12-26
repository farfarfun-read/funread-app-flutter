package com.farfarfun.funread.ui.book.read

import android.content.DialogInterface
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity
import androidx.fragment.app.activityViewModels
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.base.chooseOption
import com.farfarfun.funread.utils.ChineseUtils
import com.github.liuyueyi.quick.transfer.constants.TransType
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.ui.replace.edit.ReplaceEditActivity
import com.farfarfun.funread.R
import com.farfarfun.funread.data.entities.ReplaceRule

abstract class EffectiveReplacesHost(layout: Int) : BaseDialogFragment(layout) {
    private val viewModel by activityViewModels<ReadBookViewModel>()
    private val chineseConvert = ReplaceRule(0, "繁简转换")
    private var isEdit = false
    private val book = ReadBook.book

    private val editActivity =
        registerForActivityResult(ActivityResultContracts.StartActivityForResult()) {
            if (it.resultCode == AppCompatActivity.RESULT_OK) {
                isEdit = true
            }
        }

    protected fun activeRules(): List<ReplaceRule> {
        val rules = ReadBook.curTextChapter?.effectiveReplaceRules.orEmpty()
        return if (AppConfig.chineseConverterType > 0) rules + chineseConvert else rules
    }

    protected fun open(rule: ReplaceRule) {
        if (ReadBook.book !== book) return
        if (rule === chineseConvert) chooseChineseConversion()
        else editActivity.launch(ReplaceEditActivity.startIntent(requireContext(), rule.id))
    }

    override fun onDismiss(dialog: DialogInterface) {
        super.onDismiss(dialog)
        if (isEdit && book != null && ReadBook.book === book) {
            viewModel.replaceRuleChanged()
        }
    }

    private fun chooseChineseConversion() {
        val owner = view ?: return
        val modes = resources.getStringArray(R.array.chinese_mode).toList()
        requireActivity().chooseOption(R.string.chinese_converter, modes) { index ->
            if (view !== owner || ReadBook.book !== book || index !in modes.indices) return@chooseOption
            if (AppConfig.chineseConverterType != index) {
                AppConfig.chineseConverterType = index
                ChineseUtils.unLoad(*TransType.entries.toTypedArray())
                isEdit = true
            }
        }
    }
}
