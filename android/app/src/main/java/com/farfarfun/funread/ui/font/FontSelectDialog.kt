package com.farfarfun.funread.ui.font

import android.content.Context
import android.graphics.Typeface
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.View
import androidx.documentfile.provider.DocumentFile
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.PreferKey
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.dialogs.SelectItem
import com.farfarfun.funread.lib.permission.Permissions
import com.farfarfun.funread.lib.permission.PermissionsCompat
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.FileUtils
import com.farfarfun.funread.utils.RealPathUtil
import com.farfarfun.funread.utils.cnCompare
import com.farfarfun.funread.utils.externalFiles
import com.farfarfun.funread.utils.getPrefString
import com.farfarfun.funread.utils.isContentScheme
import com.farfarfun.funread.utils.list
import com.farfarfun.funread.utils.listFileDocs
import com.farfarfun.funread.utils.printOnDebug
import com.farfarfun.funread.utils.putPrefString
import com.farfarfun.funread.utils.setLayout
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.launch
import java.io.File
import java.net.URLDecoder

internal fun fontName(path: String) = runCatching {
    URLDecoder.decode(path, "utf-8")
}.getOrNull()?.substringAfterLast(File.separator)

internal fun Context.fontPreview(item: FileDoc): Typeface? = runCatching {
    if (!item.isContentScheme) {
        Typeface.createFromFile(item.uri.path!!)
    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
        contentResolver.openFileDescriptor(item.uri, "r")?.use {
            Typeface.Builder(it.fileDescriptor).build()
        }
    } else {
        Typeface.createFromFile(RealPathUtil.getPath(this, item.uri))
    }
}.onFailure {
    it.printOnDebug()
    AppLog.put("读取字体 ${item.name} 出错\n${it.localizedMessage}", it, true)
}.getOrNull()

/**
 * 字体选择对话框
 */
class FontSelectDialog : BaseDialogFragment(FontAdapter.layout) {
    private val fontRegex = Regex("(?i).*\\.[ot]tf")
    private lateinit var adapter: FontAdapter
    private val selectFontDir = registerForActivityResult(HandleFileContract()) {
        it.uri?.let { uri ->
            if (uri.isContentScheme()) {
                putPrefString(PreferKey.fontFolder, uri.toString())
                val doc = DocumentFile.fromTreeUri(requireContext(), uri)
                if (doc != null) {
                    loadFontFiles(FileDoc.fromDocumentFile(doc))
                } else {
                    RealPathUtil.getPath(requireContext(), uri)?.let { path ->
                        loadFontFilesByPermission(path)
                    }
                }
            } else {
                uri.path?.let { path ->
                    putPrefString(PreferKey.fontFolder, path)
                    loadFontFilesByPermission(path)
                }
            }
        }
    }

    override fun onStart() {
        super.onStart()
        setLayout(0.9f, 0.9f)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        adapter = FontAdapter.attach(this, callBack?.curFontPath.orEmpty())
        val fontPath = getPrefString(PreferKey.fontFolder)
        if (fontPath.isNullOrEmpty()) {
            openFolder()
        } else {
            if (fontPath.isContentScheme()) {
                val doc = DocumentFile.fromTreeUri(requireContext(), Uri.parse(fontPath))
                if (doc?.canRead() == true) {
                    loadFontFiles(FileDoc.fromDocumentFile(doc))
                } else {
                    openFolder()
                }
            } else {
                loadFontFilesByPermission(fontPath)
            }
        }
    }

    internal fun selectSystem(index: Int) {
        require(index in resources.getStringArray(R.array.system_typefaces).indices)
        AppConfig.systemTypefaces = index
        callBack?.selectFont("")
        dismissAllowingStateLoss()
    }

    internal fun openFolder() {
        lifecycleScope.launch {
            val defaultPath = "SD${File.separator}Fonts"
            selectFontDir.launch {
                otherActions = arrayListOf(SelectItem(defaultPath, -1))
            }
        }
    }

    private fun getLocalFonts(): ArrayList<FileDoc> {
        val path = FileUtils.getPath(requireContext().externalFiles, "font")
        return File(path).listFileDocs()
    }

    private fun loadFontFilesByPermission(path: String) {
        PermissionsCompat.Builder()
            .addPermissions(*Permissions.Group.STORAGE)
            .rationale(R.string.tip_perm_request_storage)
            .onGranted {
                loadFontFiles(
                    FileDoc.fromFile(File(path))
                )
            }
            .request()
    }

    private fun loadFontFiles(fileDoc: FileDoc) {
        execute {
            val fontItems = fileDoc.list() ?: ArrayList()
            mergeFontItems(fontItems, getLocalFonts())
        }.onSuccess {
            adapter.setItems(it)
        }.onError {
            AppLog.put("加载字体文件失败\n${it.localizedMessage}", it)
            toastOnUi("getFontFiles:${it.localizedMessage}")
        }
    }

    private fun mergeFontItems(
        items1: ArrayList<FileDoc>,
        items2: ArrayList<FileDoc>
    ): List<FileDoc> {
        val all = items1 + items2
        val selected = if (NativeCore.available) {
            NativeCore.fontFiles(Array(all.size) { all[it].name.toCharArray() }, items1.size)
        } else null
        val items = selected?.map { all[it] } ?: all.filterIndexed { index, item ->
            item.name.matches(fontRegex) && (index < items1.size || items1.none { it.name == item.name })
        }
        return items.sortedWith { o1, o2 ->
            o1.name.cnCompare(o2.name)
        }
    }

    internal fun onFontSelect(docItem: FileDoc) {
        execute {
            callBack?.selectFont(docItem.toString())
        }.onSuccess {
            dismissAllowingStateLoss()
        }
    }

    private val callBack: CallBack?
        get() = (parentFragment as? CallBack) ?: (activity as? CallBack)

    interface CallBack {
        fun selectFont(path: String)
        val curFontPath: String
    }
}
