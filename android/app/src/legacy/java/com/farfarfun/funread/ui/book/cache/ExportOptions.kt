package com.farfarfun.funread.ui.book.cache

import android.annotation.SuppressLint
import android.view.View
import com.farfarfun.funread.constant.AppLog
import androidx.appcompat.app.AlertDialog
import com.google.android.material.textfield.TextInputLayout
import com.farfarfun.funread.databinding.DialogSelectSectionExportBinding
import com.farfarfun.funread.help.book.getExportFileName
import com.farfarfun.funread.help.book.tryParesExportFileName
import com.farfarfun.funread.utils.verificationField
import splitties.init.appCtx
import com.farfarfun.funread.R
import com.farfarfun.funread.databinding.DialogEditTextBinding
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.dialogs.alert

@SuppressLint("SetTextI18n")
internal fun CacheActivity.alertExportFileName() {
    alert(R.string.export_file_name) {
        val message = "Variable: name, author."
        setMessage(message)
        val alertBinding = DialogEditTextBinding.inflate(layoutInflater).apply {
            editView.hint = "file name js"
            editView.setText(AppConfig.bookExportFileName)
        }
        customView { alertBinding.root }
        okButton {
            AppConfig.bookExportFileName = alertBinding.editView.text?.toString()
        }
        cancelButton()
    }
}

/**
 * 配置自定义导出对话框
 *
 * @param path  导出路径
 * @param position  book位置
 * @author Discut
 * @since 1.0.0
 */
internal fun CacheActivity.configExportSection(path: String, position: Int) {

    val alertBinding = DialogSelectSectionExportBinding.inflate(layoutInflater)
        .apply {
            fun verifyExportFileNameJsStr(js: String): Boolean {
                return tryParesExportFileName(js) && etEpubFilename.text.toString()
                    .isNotEmpty()
            }

            fun enableLyEtEpubFilenameIcon() {
                lyEtEpubFilename.endIconMode = TextInputLayout.END_ICON_CUSTOM
                lyEtEpubFilename.setEndIconOnClickListener {
                    adapter.getItem(position)?.run {
                        lyEtEpubFilename.helperText =
                            if (verifyExportFileNameJsStr(etEpubFilename.text.toString()))
                                "${resources.getString(R.string.result_analyzed)}: ${
                                    getExportFileName(
                                        "epub",
                                        1,
                                        etEpubFilename.text.toString()
                                    )
                                }"
                            else "Error"
                    } ?: run {
                        lyEtEpubFilename.helperText = "Error"
                        AppLog.put("未找到书籍，position is $position")
                    }
                }
            }
            etEpubSize.setText("1")
            // lyEtEpubFilename.endIconMode = TextInputLayout.END_ICON_NONE
            etEpubFilename.text?.append(AppConfig.episodeExportFileName)
            // 存储解析文件名的jsStr
            etEpubFilename.let {
                it.setOnFocusChangeListener { _, hasFocus ->
                    if (hasFocus)
                        return@setOnFocusChangeListener
                    it.text?.run {
                        if (verifyExportFileNameJsStr(toString())) {
                            AppConfig.episodeExportFileName = toString()
                        }
                    }
                }
            }
            tvAllExport.setOnClickListener {
                cbAllExport.callOnClick()
            }
            tvSelectExport.setOnClickListener {
                cbSelectExport.callOnClick()
            }
            cbSelectExport.onCheckedChangeListener = { _, isChecked ->
                if (isChecked) {
                    etEpubSize.isEnabled = true
                    etInputScope.isEnabled = true
                    etEpubFilename.isEnabled = true
                    enableLyEtEpubFilenameIcon()
                    cbAllExport.isChecked = false
                }
            }
            cbAllExport.onCheckedChangeListener = { _, isChecked ->
                if (isChecked) {
                    etEpubSize.isEnabled = false
                    etInputScope.isEnabled = false
                    etEpubFilename.isEnabled = false
                    lyEtEpubFilename.endIconMode = TextInputLayout.END_ICON_NONE
                    cbSelectExport.isChecked = false
                }
            }

            etInputScope.onFocusChangeListener =
                View.OnFocusChangeListener { _, hasFocus ->
                    if (hasFocus) {
                        etInputScope.hint = "1-5,8,10-18"
                    } else {
                        etInputScope.hint = ""
                    }
                }

            // 默认选择自定义导出
            cbSelectExport.callOnClick()
        }
    val alertDialog = alert(titleResource = R.string.select_section_export) {
        customView { alertBinding.root }
        positiveButton(R.string.ok)
        cancelButton()
    }
    alertDialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
        alertBinding.apply {
            if (cbAllExport.isChecked) {
                startExport(path, position)
                alertDialog.hide()
                return@apply
            }
            val epubScope = etInputScope.text.toString()
            if (!verificationField(epubScope)) {
                etInputScope.error = appCtx.getString(R.string.error_scope_input)//"请输入正确的范围"
                return@apply
            }
            etInputScope.error = null
            val epubSize = etEpubSize.text.toString().toIntOrNull() ?: 1
            startExport(path, position, epubScope, epubSize)
            alertDialog.hide()
        }

    }
}
