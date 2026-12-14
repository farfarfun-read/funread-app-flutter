package com.farfarfun.funread.ui.file

import com.farfarfun.funread.R
import com.farfarfun.funread.databinding.DialogEditTextBinding
import com.farfarfun.funread.lib.dialogs.SelectItem
import com.farfarfun.funread.lib.dialogs.alert

internal fun HandleFileActivity.showFileActions(title: String, actions: List<SelectItem<Int>>) {
    alert(title) {
        items(actions) { _, _, index -> chooseFileAction(index) }
        onCancelled { finish() }
    }
}

internal fun HandleFileActivity.showInputDirectoryDialog() {
    val binding = DialogEditTextBinding.inflate(layoutInflater)
    binding.editView.hint = getString(R.string.enter_directory_path)
    alert(getString(R.string.manual_input)) {
        customView { binding.root }
        okButton { acceptDirectory(binding.editView.text.toString()) }
        onDismiss { finish() }
        cancelButton()
    }
}
