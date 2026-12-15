package com.farfarfun.funread.ui.book.cache

import android.annotation.SuppressLint
import com.farfarfun.funread.R
import com.farfarfun.funread.databinding.DialogEditTextBinding
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.dialogs.alert
import com.farfarfun.funread.lib.dialogs.selector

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

internal fun CacheActivity.showExportTypeConfig(exportTypes: List<String>) {
    selector(R.string.export_type, exportTypes) { _, i ->
        AppConfig.exportType = i
    }
}
