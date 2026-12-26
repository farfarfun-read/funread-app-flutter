package com.farfarfun.funread.ui.association

import android.os.Bundle
import androidx.activity.viewModels
import com.farfarfun.funread.R
import com.farfarfun.funread.api.externalImport
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.base.readerConfirmation
import com.farfarfun.funread.databinding.ActivityTranslucenceBinding
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding

class OnLineImportActivity : VMBaseActivity<ActivityTranslucenceBinding, OnLineImportViewModel>() {
    override val binding by viewBinding(ActivityTranslucenceBinding::inflate)
    override val viewModel by viewModels<OnLineImportViewModel>()

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        val (target, url) = externalImport(intent.data) ?: return finish()
        viewModel.successLive.observe(this) { showImport(it.first, it.second) }
        viewModel.errorLive.observe(this) {
            readerConfirmation(R.string.error, it, negative = 0) { finish() }
        }
        viewModel.installed.observe(this) {
            readerConfirmation(R.string.success, "导入排版成功", negative = 0) { finish() }
        }
        if (viewModel.requested || supportFragmentManager.fragments.isNotEmpty()) return
        if (target == "readConfig" || target == "detect") {
            readerConfirmation(R.string.confirm_online_import, "是否从以下地址下载并导入配置？\n\n$url",
                negative = android.R.string.cancel) { confirmed ->
                if (confirmed == true) viewModel.download(url, target == "readConfig") else finish()
            }
        } else showImport(target, url)
    }
}
