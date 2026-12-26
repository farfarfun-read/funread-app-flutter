package com.farfarfun.funread.ui.qrcode

import android.content.Intent
import android.net.Uri
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderFlutterActivity
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.utils.inputStream
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.withContext

class QrCodeActivity : ReaderFlutterActivity("qrActions") {
    override val labels = mapOf(
        "title" to R.string.scan_qr_code, "gallery" to R.string.gallery, "permission" to R.string.qr_per,
        "torch" to R.string.scan_torch
    )
    override fun settings() = mapOf("ink" to AppConfig.isEInkMode)

    private var pending: CompletableDeferred<Uri?>? = null
    private val selectImage = registerForActivityResult(HandleFileContract()) {
        pending?.complete(it.uri)
    }

    private suspend fun gallery(): ByteArray? {
        check(pending == null)
        val selection = CompletableDeferred<Uri?>()
        pending = selection
        return try {
            selectImage.launch { mode = HandleFileContract.IMAGE }
            val uri = selection.await() ?: return null
            withContext(IO) {
                uri.inputStream(this@QrCodeActivity).getOrThrow().use { it.readBytes() }
            }
        } finally {
            pending = null
        }
    }

    override suspend fun handle(call: MethodCall): Any? = when (call.method) {
        "back" -> finish()
        "gallery" -> gallery()
        "result" -> {
            setResult(RESULT_OK, Intent().putExtra("result", call.arguments as String?))
            finish()
        }
        else -> error("Unknown QR action")
    }
}
