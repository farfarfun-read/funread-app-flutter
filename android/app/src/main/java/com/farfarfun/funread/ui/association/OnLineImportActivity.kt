package com.farfarfun.funread.ui.association

import android.os.Bundle
import androidx.activity.viewModels
import com.farfarfun.funread.R
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.databinding.ActivityTranslucenceBinding
import com.farfarfun.funread.lib.dialogs.alert
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding

/**
 * 网络一键导入
 * 格式: funread://import/{path}?src={url}
 */
class OnLineImportActivity :
    VMBaseActivity<ActivityTranslucenceBinding, OnLineImportViewModel>() {

    override val binding by viewBinding(ActivityTranslucenceBinding::inflate)
    override val viewModel by viewModels<OnLineImportViewModel>()

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        viewModel.successLive.observe(this) {
            showImport(it.first, it.second)
        }
        viewModel.errorLive.observe(this) {
            finallyDialog(getString(R.string.error), it)
        }
        intent.data?.let {
            val url = it.getQueryParameter("src")
            if (url.isNullOrEmpty()) {
                finish()
                return
            }
            val kind = if (NativeCore.available) {
                NativeCore.importRoute(it.path.orEmpty(), it.host.orEmpty())
            } else null
            when (val target = kind ?: legacyImportRoute(it.path, it.host)) {
                "readConfig" -> confirmOnlineImport(url) {
                    viewModel.getBytes(url) { bytes ->
                        viewModel.importReadConfig(bytes, this::finallyDialog)
                    }
                }
                "detect" -> confirmOnlineImport(url) {
                    viewModel.determineType(url, this::finallyDialog)
                }
                else -> showImport(target, url)
            }
        }
    }

    private fun confirmOnlineImport(url: String, onConfirm: () -> Unit) {
        var confirmed = false
        alert("确认在线导入", "是否从以下地址下载并导入配置？\n\n$url") {
            okButton {
                confirmed = true
                onConfirm()
            }
            cancelButton()
            onDismiss {
                if (!confirmed) {
                    finish()
                }
            }
        }
    }

    private fun finallyDialog(title: String, msg: String) {
        alert(title, msg) {
            okButton()
            onDismiss {
                finish()
            }
        }
    }

}
