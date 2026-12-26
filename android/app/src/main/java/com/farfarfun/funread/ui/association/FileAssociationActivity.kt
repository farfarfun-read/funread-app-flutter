package com.farfarfun.funread.ui.association

import android.os.Bundle
import androidx.activity.viewModels
import androidx.core.view.postDelayed
import com.farfarfun.funread.R
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.base.readerConfirmation
import com.farfarfun.funread.databinding.ActivityTranslucenceBinding
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.permission.Permissions
import com.farfarfun.funread.lib.permission.PermissionsCompat
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.utils.canRead
import com.farfarfun.funread.utils.isContentScheme
import com.farfarfun.funread.utils.isFileScheme
import com.farfarfun.funread.utils.startActivity
import com.farfarfun.funread.utils.startActivityForBook
import com.farfarfun.funread.utils.toastOnUi
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding

class FileAssociationActivity : VMBaseActivity<ActivityTranslucenceBinding, FileAssociationViewModel>() {
    override val binding by viewBinding(ActivityTranslucenceBinding::inflate)
    override val viewModel by viewModels<FileAssociationViewModel>()

    private val picker = registerForActivityResult(HandleFileContract()) { result ->
        val storage = result.uri?.toString()
        if (storage != null) AppConfig.defaultBookTreeUri = storage
        else toastOnUi(assets.open("storageHelp.md").bufferedReader().use { it.readText() })
        viewModel.open(storage)
    }

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        val data = intent.data ?: return finish()
        if (!data.isContentScheme() && !data.isFileScheme()) {
            startActivity<OnLineImportActivity> { this.data = data }
            return finish()
        }
        binding.rotateLoading.visible()
        viewModel.successLive.observe(this) {
            binding.rotateLoading.gone()
            showImport(it.first, it.second)
        }
        viewModel.errorLive.observe(this) {
            binding.rotateLoading.gone()
            toastOnUi(it)
            binding.root.postDelayed(2000) { finish() }
        }
        viewModel.openBook.observe(this) {
            binding.rotateLoading.gone()
            startActivityForBook(it)
            finish()
        }
        viewModel.confirm.observe(this) { name ->
            if (name == null) return@observe
            binding.rotateLoading.gone()
            readerConfirmation(R.string.draw, getString(R.string.file_not_supported, name), R.string.yes) {
                if (it == true) viewModel.accept() else finish()
            }
        }
        viewModel.chooseFolder.observe(this) { needed ->
            if (needed) {
                viewModel.chooseFolder.value = false
                picker.launch {
                    title = getString(R.string.select_book_folder)
                    mode = HandleFileContract.DIR_SYS
                }
            }
        }
        if (viewModel.started) return
        if (data.isContentScheme() && data.canRead()) {
            viewModel.dispatchIntent(data)
        } else {
            PermissionsCompat.Builder()
                .addPermissions(*Permissions.Group.STORAGE)
                .rationale(R.string.tip_perm_request_storage)
                .onGranted { viewModel.dispatchIntent(data) }
                .onDenied { viewModel.errorLive.value = "请求存储权限失败。" }
                .request()
        }
    }
}
