package com.farfarfun.funread.ui.file

import android.content.DialogInterface
import android.graphics.drawable.GradientDrawable
import androidx.core.os.bundleOf
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderListDialog
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.lib.dialogs.SelectItem
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.theme.backgroundColor
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.windowSize
import io.flutter.plugin.common.MethodCall

internal fun HandleFileActivity.showFileActions(title: String, actions: List<SelectItem<Int>>) {
    if (supportFragmentManager.fragments.any { it is FileActionsDialog || it is FilePickerDialog }) return
    FileActionsDialog().apply {
        arguments = bundleOf("title" to title, "items" to actions.map { it.title }.toTypedArray())
    }.show(supportFragmentManager, "fileActions")
}

internal fun HandleFileActivity.showInputDirectoryDialog() {
    val title = getString(R.string.manual_input)
    FileActionsDialog().apply {
        arguments = bundleOf("title" to title, "manual" to true)
    }.show(supportFragmentManager, "manualPath")
}

class FileActionsDialog : ReaderListDialog() {
    private val manual get() = requireArguments().getBoolean("manual")
    private val titles get() = requireArguments().getStringArray("items").orEmpty()
    override fun panel() = Panel()

    override fun onStart() {
        super.onStart()
        val window = dialog?.window ?: return
        val size = requireActivity().windowManager.windowSize
        if (!AppConfig.isEInkMode) {
            window.setBackgroundDrawable(GradientDrawable().apply {
                setColor(requireContext().backgroundColor)
                cornerRadius = 12.dpToPx().toFloat()
            })
            window.decorView.clipToOutline = true
        }
        val width = if (manual) (size.widthPixels * 0.95f).toInt() else size.widthPixels
        val height = if (manual) 150 else 62 + 48 * titles.size
        window.setLayout(width, height.dpToPx().coerceAtMost(size.heightPixels))
    }

    override fun onCancel(dialog: DialogInterface) {
        activity?.finish()
        super.onCancel(dialog)
    }

    class Panel : ReaderPane("fileActions") {
        private val menu get() = requireParentFragment() as FileActionsDialog
        override val labels = mapOf("hint" to R.string.enter_directory_path)
        override fun settings() = mapOf(
            "title" to menu.requireArguments().getString("title").orEmpty(),
            "items" to menu.titles.toList(),
            "manual" to menu.manual,
            "card" to requireContext().backgroundColor
        )

        override suspend fun handle(call: MethodCall): Any? {
            val owner = requireActivity() as HandleFileActivity
            if (menu.manual) {
                require(call.method == "confirm" || call.method == "cancel")
                if (call.method == "confirm") owner.acceptDirectory(call.arguments as String)
                menu.dismissAllowingStateLoss()
                owner.finish()
                return null
            }
            require(call.method == "select")
            val index = call.arguments as Int
            require(index in menu.titles.indices)
            menu.dismissAllowingStateLoss()
            owner.chooseFileAction(index)
            return null
        }
    }
}
