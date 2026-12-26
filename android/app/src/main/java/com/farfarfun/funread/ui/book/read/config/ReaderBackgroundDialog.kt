package com.farfarfun.funread.ui.book.read.config

import android.content.DialogInterface
import android.net.Uri
import android.view.Gravity
import android.view.ViewGroup
import android.view.WindowManager
import androidx.core.graphics.toColorInt
import com.farfarfun.funread.R
import com.farfarfun.funread.api.ReaderStyleExport
import com.farfarfun.funread.api.importReaderStyle
import com.farfarfun.funread.api.saveReaderBackground
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.ReadBookConfig
import com.farfarfun.funread.lib.dialogs.SelectItem
import com.farfarfun.funread.lib.permission.Permissions
import com.farfarfun.funread.lib.permission.PermissionsCompat
import com.farfarfun.funread.ui.book.read.ReadBookActivity
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.utils.isContentScheme
import com.farfarfun.funread.utils.longToast
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.printOnDebug
import com.farfarfun.funread.utils.toastOnUi

abstract class ReaderBackgroundDialog(layout: Int) : BaseDialogFragment(layout) {

    companion object {
        const val TEXT_COLOR = 121
        const val BG_COLOR = 122
    }

    private val importFormNet = "网络导入"
    private val selectBgImage = registerForActivityResult(HandleFileContract()) {
        it.uri?.let { uri ->
            setBgFromUri(uri)
        }
    }
    private val selectExportDir = registerForActivityResult(HandleFileContract()) {
        it.uri?.let { uri ->
            exportConfig(uri)
        }
    }
    private val selectImportDoc = registerForActivityResult(HandleFileContract()) {
        it.uri?.let { uri ->
            if (uri.path == "/$importFormNet") {
                importNetConfigAlert()
            } else {
                importConfig { importReaderStyle(uri) }
            }
        }
    }

    override fun onStart() {
        super.onStart()
        dialog?.window?.run {
            clearFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND)
            setBackgroundDrawableResource(R.color.background)
            decorView.setPadding(0, 0, 0, 0)
            val attr = attributes
            attr.dimAmount = 0.0f
            attr.gravity = Gravity.BOTTOM
            attributes = attr
            setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)
        }
    }

    override fun onDismiss(dialog: DialogInterface) {
        super.onDismiss(dialog)
        ReadBookConfig.save()
        (activity as ReadBookActivity).bottomDialog--
    }

    protected abstract fun importNetConfigAlert()

    protected fun chooseImage() {
        selectBgImage.launch {
            mode = HandleFileContract.IMAGE
        }
    }

    protected fun chooseColor(text: Boolean) = with(ReadBookConfig.durConfig) {
        val color = when {
            text -> curTextColor()
            curBgType() == 0 -> curBgStr().toColorInt()
            else -> "#015A86".toColorInt()
        }
        requireActivity().chooseReaderColor(if (text) TEXT_COLOR else BG_COLOR, color)
    }

    protected fun chooseImport() {
        selectImportDoc.launch {
            mode = HandleFileContract.FILE
            title = getString(R.string.import_str)
            allowExtensions = arrayOf("zip")
            otherActions = arrayListOf(SelectItem(importFormNet, -1))
        }
    }

    protected fun chooseExport() {
        selectExportDir.launch { title = getString(R.string.export_str) }
    }

    protected fun deleteStyle() {
        if (ReadBookConfig.deleteDur()) {
            postEvent(EventBus.UP_CONFIG, arrayListOf(1, 2, 12, 5))
            dismissAllowingStateLoss()
        } else {
            toastOnUi("数量已是最少,不能删除.")
        }
    }

    private fun exportConfig(uri: Uri) {
        val archive = ReaderStyleExport()
        execute {
            archive.write(uri)
        }.onSuccess {
            toastOnUi("导出成功, 文件名为 $it")
        }.onError {
            it.printOnDebug()
            AppLog.put("导出失败:${it.localizedMessage}", it)
            longToast("导出失败:${it.localizedMessage}")
        }
    }

    protected fun importNetConfig(url: String) {
        importConfig { importReaderStyle(url) }
    }

    private fun importConfig(load: suspend () -> ReadBookConfig.Config) {
        val target = ReadBookConfig.durConfig
        val before = target.copy()
        val layout = ReadBookConfig.config.copy()
        execute {
            load()
        }.onSuccess {
            check(ReadBookConfig.durConfig === target && target == before && ReadBookConfig.config == layout) {
                "阅读样式已更改，请重新导入"
            }
            ReadBookConfig.durConfig = it
            postEvent(EventBus.UP_CONFIG, arrayListOf(1, 2, 5))
            toastOnUi("导入成功")
        }.onError {
            it.printOnDebug()
            longToast("导入失败:${it.localizedMessage}")
        }
    }

    private fun setBgFromUri(uri: Uri) {
        val target = ReadBookConfig.durConfig
        val before = target.curBgType() to target.curBgStr()
        val night = AppConfig.isNightTheme
        val eink = AppConfig.isEInkMode
        fun saveImage() {
            execute {
                saveReaderBackground(uri)
            }.onSuccess {
                check(ReadBookConfig.durConfig === target && AppConfig.isNightTheme == night &&
                    AppConfig.isEInkMode == eink && before == (target.curBgType() to target.curBgStr())) {
                    "阅读背景已更改，请重新选择"
                }
                target.setCurBg(2, it)
                postEvent(EventBus.UP_CONFIG, arrayListOf(1))
            }.onError {
                longToast("设置背景失败:${it.localizedMessage}")
            }
        }
        if (uri.isContentScheme()) saveImage()
        else PermissionsCompat.Builder()
            .addPermissions(*Permissions.Group.STORAGE)
            .rationale(R.string.get_storage_per)
            .onGranted(::saveImage)
            .request()
    }
}
