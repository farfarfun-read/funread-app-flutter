package com.farfarfun.funread.ui.file

import android.content.DialogInterface
import androidx.core.os.bundleOf
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderListDialog
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.lib.dialogs.SelectItem
import com.farfarfun.funread.utils.getCompatColor
import io.flutter.plugin.common.MethodCall

internal fun HandleFileActivity.showFileActions(title: String, actions: List<SelectItem<Int>>) {
    if (supportFragmentManager.findFragmentByTag("fileActions") != null) return
    FileActionsDialog().apply {
        arguments = bundleOf("title" to title, "items" to actions.map { it.title }.toTypedArray())
    }.show(supportFragmentManager, "fileActions")
}

class FileActionsDialog : ReaderListDialog() {
    private val titles get() = requireArguments().getStringArray("items").orEmpty()
    override fun panel() = Panel()

    override fun onStart() {
        super.onStart()
        resize(72 + 48 * titles.size)
    }

    override fun onCancel(dialog: DialogInterface) {
        activity?.finish()
        super.onCancel(dialog)
    }

    class Panel : ReaderPane("fileActions") {
        private val menu get() = requireParentFragment() as FileActionsDialog
        override val labels = emptyMap<String, Int>()
        override fun settings() = mapOf(
            "title" to menu.requireArguments().getString("title").orEmpty(),
            "items" to menu.titles.toList(),
            "card" to requireContext().getCompatColor(R.color.background_card)
        )

        override suspend fun handle(call: MethodCall): Any? {
            require(call.method == "select")
            val index = call.arguments as Int
            require(index in menu.titles.indices)
            val owner = requireActivity() as HandleFileActivity
            menu.dismissAllowingStateLoss()
            owner.chooseFileAction(index)
            return null
        }
    }
}
