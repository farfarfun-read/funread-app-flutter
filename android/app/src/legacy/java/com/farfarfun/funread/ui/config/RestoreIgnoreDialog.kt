package com.farfarfun.funread.ui.config

import com.farfarfun.funread.R
import com.farfarfun.funread.help.storage.BackupConfig
import com.farfarfun.funread.lib.dialogs.alert

internal fun BackupConfigFragment.backupIgnore() {
    val checkedItems = BooleanArray(BackupConfig.ignoreKeys.size) {
        BackupConfig.ignoreConfig[BackupConfig.ignoreKeys[it]] ?: false
    }
    alert(R.string.restore_ignore) {
        multiChoiceItems(BackupConfig.ignoreTitle, checkedItems) { _, which, isChecked ->
            BackupConfig.ignoreConfig[BackupConfig.ignoreKeys[which]] = isChecked
        }
        onDismiss {
            BackupConfig.saveIgnoreConfig()
        }
    }
}
