package com.farfarfun.funread.ui.file

import android.content.DialogInterface
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.view.View
import androidx.fragment.app.FragmentManager
import androidx.fragment.app.viewModels
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.theme.getPrimaryDisabledTextColor
import com.farfarfun.funread.lib.theme.getPrimaryTextColor
import com.farfarfun.funread.ui.file.HandleFileContract.Companion.FILE
import com.farfarfun.funread.utils.FileUtils
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.toastOnUi
import io.flutter.plugin.common.MethodCall
import java.io.File

class FilePickerDialog : BaseDialogFragment(R.layout.dialog_flutter_content) {
    companion object {
        const val tag = "FileChooserDialog"

        fun show(
            manager: FragmentManager,
            mode: Int = FILE,
            title: String? = null,
            initPath: String? = null,
            isShowHideDir: Boolean = false,
            allowExtensions: Array<String>? = null,
        ) {
            FilePickerDialog().apply {
                val bundle = Bundle()
                bundle.putInt("mode", mode)
                bundle.putString("title", title)
                bundle.putBoolean("isShowHideDir", isShowHideDir)
                bundle.putString("initPath", initPath)
                bundle.putStringArray("allowExtensions", allowExtensions)
                arguments = bundle
            }.show(manager, tag)
        }
    }

    private val model by viewModels<FilePickerViewModel>()

    override fun onStart() {
        super.onStart()
        setLayout(0.9f, 0.8f)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        model.initData(arguments)
        if (childFragmentManager.findFragmentById(R.id.dialog_flutter_content) == null) {
            childFragmentManager.beginTransaction().add(R.id.dialog_flutter_content, Panel()).commitNow()
        }
    }

    private fun setResultData(path: String) {
        val data = Intent().setData(Uri.fromFile(File(path)))
        (parentFragment as? CallBack)?.onResult(data)
        (activity as? CallBack)?.onResult(data)
    }

    override fun onDismiss(dialog: DialogInterface) {
        super.onDismiss(dialog)
        activity?.finish()
    }

    interface CallBack {
        fun onResult(data: Intent)
    }

    class Panel : ReaderPane("filePicker") {
        private val picker get() = requireParentFragment() as FilePickerDialog
        private val model get() = picker.model
        private var rows = emptyList<File>()
        private var revision = 0

        override val labels = mapOf("create" to R.string.create_folder)
        override fun settings() = requireContext().run {
            fileColors() + mapOf(
                "title" to (picker.arguments?.getString("title")
                    ?: getString(if (model.isSelectDir) R.string.folder_chooser else R.string.file_chooser)),
                "create" to drawableBytes(R.drawable.ic_create_folder_outline),
                "text" to getPrimaryTextColor(!AppConfig.isNightTheme),
                "disabled" to getPrimaryDisabledTextColor(!AppConfig.isNightTheme)
            )
        }

        private fun allowed(file: File): Boolean {
            val extensions = model.allowExtensions
            return model.isSelectFile && (extensions.isNullOrEmpty() || FileUtils.getExtension(file.path) in extensions)
        }

        private fun publish(files: List<File>) {
            rows = files
            channel.invokeMethod("rows", mapOf(
                "revision" to ++revision,
                "path" to model.subDocs.map { it.name },
                "items" to files.map { file ->
                    val icon = when {
                        file == model.lastDir -> "up"
                        file.isDirectory -> "folder"
                        else -> "file"
                    }
                    mapOf("name" to file.name, "icon" to icon, "enabled" to (icon != "file" || allowed(file)))
                }
            ))
        }

        override suspend fun handle(call: MethodCall): Any? {
            if (call.method == "load") {
                model.filesLiveData.observe(viewLifecycleOwner, ::publish)
                return null
            }
            if (call.argument<Int>("revision") != revision) return null
            val index = call.argument<Int>("index") ?: -1
            val dirs = model.subDocs
            when (call.method) {
                "path" -> {
                    require(index in 0..dirs.size)
                    dirs.subList(index, dirs.size).clear()
                }
                "open" -> {
                    val item = rows.getOrNull(index) ?: return null
                    if (item == model.lastDir) dirs.removeLastOrNull()
                    else if (item.parentFile == model.lastDir && item.isDirectory) dirs.add(item)
                    else return null
                }
                "create" -> {
                    val text = call.argument<String>("name").orEmpty().trim()
                    if (text.isEmpty()) toastOnUi("文件夹名不能为空") else model.createFolder(text)
                    return null
                }
                "confirm" -> {
                    val file = if (model.isSelectDir) model.lastDir else rows.getOrNull(index)?.takeIf {
                        it.parentFile == model.lastDir && it.isFile && allowed(it)
                    }
                    if (file == null) toastOnUi("请选择文件") else {
                        picker.setResultData(file.path)
                        picker.dismissAllowingStateLoss()
                    }
                    return null
                }
                else -> error("Unknown file picker action")
            }
            publish(emptyList())
            model.upFiles(model.lastDir)
            return null
        }
    }
}
