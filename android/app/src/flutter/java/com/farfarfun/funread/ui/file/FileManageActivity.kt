package com.farfarfun.funread.ui.file

import androidx.activity.viewModels
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderFlutterActivity
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.ui.file.utils.FilePickerIcon
import com.farfarfun.funread.utils.openFileUri
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.withContext
import java.io.File

internal fun android.content.Context.fileIcons() = mapOf(
    "card" to ContextCompat.getColor(this, R.color.background_card),
    "folder" to FilePickerIcon.getFolder(), "file" to FilePickerIcon.getFile(),
    "up" to FilePickerIcon.getUpDir(), "arrow" to FilePickerIcon.getArrow()
)

class FileManageActivity : ReaderFlutterActivity("fileManager") {
    private val model by viewModels<FileManageViewModel>()
    private var revision = 0
    private var rows = emptyList<File>()
    private var loading = false

    override val labels = mapOf("clear" to R.string.clear)
    override fun settings() = fileIcons() + mapOf(
        "hint" to getString(R.string.screen) + " • " + getString(R.string.file_manage)
    )

    override suspend fun handle(call: MethodCall): Any? {
        if (loading) return null
        val index = call.argument<Int>("index") ?: -1
        if (call.method != "load" && call.argument<Int>("revision") != revision) return null
        loading = true
        try {
            when (call.method) {
                "load" -> Unit
                "path" -> {
                    require(index in 0..model.subDocs.size)
                    model.subDocs.subList(index, model.subDocs.size).clear()
                }
                "open", "delete" -> {
                    val item = rows.getOrNull(index) ?: return null
                    if (item == model.lastDir) {
                        if (call.method == "delete") return null
                        model.subDocs.removeLastOrNull()
                    } else {
                        val folder = withContext(IO) {
                            val root = requireNotNull(model.rootDoc).canonicalPath + File.separator
                            require(item.parentFile == model.lastDir && item.canonicalPath.startsWith(root))
                            if (call.method == "delete") item.delete()
                            item.isDirectory
                        }
                        if (call.method == "open") {
                            if (!folder) {
                                openFileUri(FileProvider.getUriForFile(this, AppConst.authority, item))
                                return null
                            }
                            model.subDocs.add(item)
                        }
                    }
                }
                else -> error("Unknown file action")
            }
            val parent = model.lastDir
            val items = withContext(IO) {
                rows = directoryFiles(parent, model.rootDoc)
                rows.map { file ->
                    val icon = when {
                        file == parent -> "up"
                        file.isDirectory -> "folder"
                        else -> "file"
                    }
                    mapOf("name" to file.name, "icon" to icon)
                }
            }
            return mapOf("revision" to ++revision, "path" to model.subDocs.map { it.name }, "items" to items)
        } finally {
            loading = false
        }
    }
}
