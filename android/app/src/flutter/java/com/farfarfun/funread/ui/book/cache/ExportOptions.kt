package com.farfarfun.funread.ui.book.cache

import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderChoiceDialog
import com.farfarfun.funread.help.config.AppConfig
import kotlinx.coroutines.launch

internal fun CacheActivity.alertExportFileName() {
    lifecycleScope.launch {
        ReaderChoiceDialog.edit(
            supportFragmentManager, getString(R.string.export_file_name), AppConfig.bookExportFileName.orEmpty(),
            hint = "file name js", message = "Variable: name, author."
        )?.let { AppConfig.bookExportFileName = it }
    }
}

internal fun CacheActivity.showExportTypeConfig(exportTypes: List<String>) {
    lifecycleScope.launch {
        ReaderChoiceDialog.choose(supportFragmentManager, getString(R.string.export_type), exportTypes)
            ?.let { AppConfig.exportType = it }
    }
}
