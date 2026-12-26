package com.farfarfun.funread.ui.file

import com.farfarfun.funread.appCtx
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.Environment
import android.webkit.MimeTypeMap
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.core.net.toUri
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.databinding.ActivityTranslucenceBinding
import com.farfarfun.funread.help.IntentData
import com.farfarfun.funread.lib.dialogs.SelectItem
import com.farfarfun.funread.lib.permission.Permissions
import com.farfarfun.funread.lib.permission.PermissionsCompat
import com.farfarfun.funread.utils.SelectImageContract
import com.farfarfun.funread.utils.checkWrite
import com.farfarfun.funread.utils.externalFiles
import com.farfarfun.funread.utils.getJsonArray
import com.farfarfun.funread.utils.isContentScheme
import com.farfarfun.funread.utils.launch
import com.farfarfun.funread.utils.toastOnUi
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import java.io.File

class HandleFileActivity :
    VMBaseActivity<ActivityTranslucenceBinding, HandleFileViewModel>(),
    FilePickerDialog.CallBack {

    override val binding by viewBinding(ActivityTranslucenceBinding::inflate)
    override val viewModel by viewModels<HandleFileViewModel>()
    private var mode = 0

    private val selectDocTree =
        registerForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri ->
            uri?.let {
                if (uri.isContentScheme()) {
                    val modeFlags =
                        Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                    contentResolver.takePersistableUriPermission(uri, modeFlags)
                }
                onResult(Intent().setData(uri))
            } ?: finish()
        }

    private val selectDoc = registerForActivityResult(ActivityResultContracts.OpenDocument()) {
        it?.let {
            if (it.isContentScheme()) {
                val modeFlags =
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                contentResolver.takePersistableUriPermission(it, modeFlags)
            }
            onResult(Intent().setData(it))
        } ?: finish()
    }

    private val selectImage = registerForActivityResult(SelectImageContract()) {
        it.uri?.let { uri ->
            onResult(Intent().setData(uri))
        } ?: finish()
    }

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        mode = intent.getIntExtra("mode", 0)
        viewModel.errorLiveData.observe(this) {
            toastOnUi(it)
            finish()
        }
        val selectList = pickerActions(mode).mapTo(arrayListOf()) { action ->
            val label = when (action) {
                HandleFileContract.DIR -> R.string.sys_folder_picker
                HandleFileContract.FILE -> R.string.sys_file_picker
                HandleFileContract.IMAGE -> R.string.sys_image_picker
                10 -> R.string.app_folder_picker
                11 -> R.string.app_file_picker
                111 -> R.string.upload_url
                112 -> R.string.manual_input
                else -> error("Unknown picker action")
            }
            SelectItem(getString(label), action)
        }
        intent.getJsonArray<SelectItem<Int>>("otherActions")?.let {
            selectList.addAll(it)
        }
        val title = intent.getStringExtra("title") ?: let {
            when (mode) {
                HandleFileContract.EXPORT -> return@let getString(R.string.export)
                HandleFileContract.DIR -> return@let getString(R.string.select_folder)
                HandleFileContract.IMAGE -> return@let getString(R.string.select_image)
                else -> return@let getString(R.string.select_file)
            }
        }
        fileActions = selectList
        showFileActions(title, selectList)
    }

    private var fileActions: List<SelectItem<Int>> = emptyList()

    internal fun chooseFileAction(index: Int) {
        val item = fileActions.getOrNull(index) ?: return
        fileActions = emptyList()
        val allowExtensions = intent.getStringArrayExtra("allowExtensions")
        when (item.value) {
            HandleFileContract.DIR -> kotlin.runCatching {
                selectDocTree.launch()
            }.onFailure {
                AppLog.put(getString(R.string.open_sys_dir_picker_error), it, true)
                checkPermissions {
                    FilePickerDialog.show(
                        supportFragmentManager,
                        mode = HandleFileContract.DIR
                    )
                }
            }

            HandleFileContract.FILE -> kotlin.runCatching {
                selectDoc.launch(typesOfExtensions(allowExtensions) {
                    MimeTypeMap.getSingleton().getMimeTypeFromExtension(it)
                })
            }.onFailure {
                AppLog.put(getString(R.string.open_sys_dir_picker_error), it, true)
                checkPermissions {
                    FilePickerDialog.show(
                        supportFragmentManager,
                        mode = HandleFileContract.FILE,
                        allowExtensions = allowExtensions
                    )
                }
            }

            HandleFileContract.IMAGE -> {
                selectImage.launch()
            }

            10 -> checkPermissions {
                @Suppress("DEPRECATION")
                lifecycleScope.launchWhenResumed {
                    FilePickerDialog.show(
                        supportFragmentManager,
                        mode = HandleFileContract.DIR
                    )
                }
            }

            11 -> checkPermissions {
                @Suppress("DEPRECATION")
                lifecycleScope.launchWhenResumed {
                    FilePickerDialog.show(
                        supportFragmentManager,
                        mode = HandleFileContract.FILE,
                        allowExtensions = allowExtensions
                    )
                }
            }

            111 -> getFileData()?.let {
                viewModel.upload(it.first, it.second, it.third) { url ->
                    val uri = url.toUri()
                    setResult(RESULT_OK, Intent().setData(uri))
                    finish()
                }
            }

            112 -> checkPermissions { // 手动输入目录路径
                showInputDirectoryDialog()
            }

            else -> {
                val path = item.title
                val uri = if (path.isContentScheme()) {
                    path.toUri()
                } else {
                    Uri.fromFile(File(path))
                }
                onResult(Intent().setData(uri))
            }
        }
    }

    internal fun acceptDirectory(inputPath: String) {
        if (inputPath.isBlank()) {
            toastOnUi(getString(R.string.empty_directory_input))
            return
        }
        val file = File(inputPath)
        if (file.exists() && file.isDirectory && isExternalStorage(file) && file.checkWrite()) {
            onResult(Intent().setData(Uri.fromFile(file)))
        } else {
            toastOnUi(getString(R.string.invalid_directory))
        }
    }

    private fun isExternalStorage(path: File): Boolean {
        if (path.canonicalPath.startsWith(appCtx.externalFiles.parent!!)) {
            return false
        }
        try {
            if (Environment.isExternalStorageEmulated(path)) {
                return true
            }
        } catch (_: IllegalArgumentException) {
        }
        try {
            if (Environment.isExternalStorageRemovable(path)) {
                return true
            }
        } catch (_: IllegalArgumentException) {
        }
        return false
    }

    private fun getFileData(): Triple<String, Any, String>? {
        val fileName = intent.getStringExtra("fileName")
        val file = intent.getStringExtra("fileKey")?.let {
            IntentData.get<Any>(it)
        }
        val contentType = intent.getStringExtra("contentType")
        if (fileName != null && file != null && contentType != null) {
            return Triple(fileName, file, contentType)
        }
        return null
    }

    private fun checkPermissions(success: (() -> Unit)? = null) {
        PermissionsCompat.Builder()
            .addPermissions(*Permissions.Group.STORAGE)
            .rationale(R.string.tip_perm_request_storage)
            .onGranted {
                success?.invoke()
            }
            .onDenied {
                finish()
            }
            .onError {
                finish()
            }
            .request()
    }

    override fun onResult(data: Intent) {
        val uri = data.data
        uri ?: let {
            finish()
            return
        }
        if (mode == HandleFileContract.EXPORT) {
            getFileData()?.let { fileData ->
                viewModel.saveToLocal(uri, fileData.first, fileData.second) { savedUri ->
                    setResult(RESULT_OK, Intent().setData(savedUri))
                    finish()
                }
            }
        } else {
            data.putExtra("value", intent.getStringExtra("value"))
            setResult(RESULT_OK, data)
            finish()
        }
    }
}
