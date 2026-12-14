package com.farfarfun.funread.ui.config

import android.content.DialogInterface
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderListDialog
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.help.storage.BackupConfig
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.theme.filletBackground
import com.farfarfun.funread.utils.showDialogFragment
import io.flutter.plugin.common.MethodCall

internal fun BackupConfigFragment.backupIgnore() = showDialogFragment<RestoreIgnoreDialog>()

class RestoreIgnoreDialog : ReaderListDialog(
    fullWidth = true, height = 62 + 48 * BackupConfig.ignoreKeys.size
) {
    override fun onStart() {
        if (!AppConfig.isEInkMode) dialog?.window?.run {
            setBackgroundDrawable(requireContext().filletBackground)
            decorView.clipToOutline = true
        }
        super.onStart()
    }

    override fun panel() = Panel()

    override fun onDismiss(dialog: DialogInterface) {
        BackupConfig.saveIgnoreConfig()
        super.onDismiss(dialog)
    }

    class Panel : ReaderPane("restoreIgnore") {
        override val labels = mapOf("title" to R.string.restore_ignore)
        override fun settings() = with(BackupConfig) {
            mapOf(
                "items" to ignoreTitle.toList(),
                "checked" to ignoreKeys.map { ignoreConfig[it] == true }
            )
        }

        override suspend fun handle(call: MethodCall): Any? {
            require(call.method == "check")
            val index = requireNotNull(call.argument<Int>("index"))
            val key = BackupConfig.ignoreKeys.getOrNull(index) ?: return null
            BackupConfig.ignoreConfig[key] = requireNotNull(call.argument<Boolean>("value"))
            return null
        }
    }
}
