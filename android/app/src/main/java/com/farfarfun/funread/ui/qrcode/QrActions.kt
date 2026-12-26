package com.farfarfun.funread.ui.qrcode

import android.view.View
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.databinding.ActivityQrcodeCaptureBinding
import com.farfarfun.funread.help.config.AppConfig
import io.flutter.plugin.common.MethodCall

internal fun QrCodeActivity.attachQrActions(binding: ActivityQrcodeCaptureBinding) {
    binding.titleBar.toolbar.visibility = View.GONE
    binding.qrActions.visibility = View.VISIBLE
    if (supportFragmentManager.findFragmentById(R.id.qr_actions) == null) {
        supportFragmentManager.beginTransaction().add(R.id.qr_actions, QrActions()).commitNow()
    }
}

class QrActions : ReaderPane("qrActions") {
    override fun shouldAttachEngineToActivity() = false
    override val labels = mapOf("title" to R.string.scan_qr_code, "gallery" to R.string.gallery)
    override fun settings() = mapOf("ink" to AppConfig.isEInkMode)

    override suspend fun handle(call: MethodCall) {
        val host = requireActivity() as QrCodeActivity
        when (call.method) {
            "back" -> host.finish()
            "gallery" -> host.chooseQrImage()
            else -> error("Unknown QR action")
        }
    }
}
