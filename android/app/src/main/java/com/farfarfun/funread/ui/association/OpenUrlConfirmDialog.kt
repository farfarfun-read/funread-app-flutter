package com.farfarfun.funread.ui.association

import android.content.Intent
import android.os.Bundle
import android.view.View
import androidx.core.net.toUri
import com.farfarfun.funread.R
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.utils.toastOnUi
import splitties.init.appCtx

class OpenUrlConfirmDialog() : OpenUrlPrompt() {

    constructor(
        uri: String,
        mimeType: String?,
        sourceOrigin: String? = null,
        sourceName: String? = null,
        sourceType: Int
    ) : this() {
        arguments = Bundle().apply {
            putString("uri", uri)
            putString("mimeType", mimeType)
            putString("sourceOrigin", sourceOrigin)
            putString("sourceName", sourceName)
            putInt("sourceType", sourceType)
        }
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        initMenu(binding.toolBar, R.menu.open_url_confirm)
        val uri = arguments?.getString("uri").orEmpty()
        if (uri.isBlank()) {
            dismiss()
            return
        }
        showPrompt("$sourceName 正在请求跳转链接/应用，是否跳转？\n\n$uri")
    }

    override fun confirm() {
        openUrl()
        dismiss()
    }

    private fun openUrl() {
        try {
            val uri = requireArguments().getString("uri").orEmpty().toUri()
            val mimeType = requireArguments().getString("mimeType")
            // 创建目标 Intent 并设置类型
            val targetIntent = Intent(Intent.ACTION_VIEW).apply {
                // 同时设置 Data 和 Type
                if (!mimeType.isNullOrBlank()) {
                    setDataAndType(uri, mimeType)
                } else {
                    data = uri
                }
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }

            // 验证是否有应用可以处理
            if (targetIntent.resolveActivity(appCtx.packageManager) != null) {
                startActivity(targetIntent)
            } else {
                toastOnUi(R.string.can_not_open)
            }
        } catch (e: Exception) {
            AppLog.put("打开链接失败", e, true)
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        activity?.finish()
    }

}
