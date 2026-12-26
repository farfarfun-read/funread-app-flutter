package com.farfarfun.funread.ui.association

import android.graphics.Bitmap
import com.bumptech.glide.Glide
import com.bumptech.glide.RequestBuilder
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.databinding.FlutterVerificationBinding
import com.farfarfun.funread.utils.dpToPx
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.util.concurrent.ExecutionException

abstract class VerificationPrompt : SourcePrompt(R.layout.flutter_verification) {
    val binding by viewBinding(FlutterVerificationBinding::bind)
    protected abstract fun submit(code: String)
    private lateinit var request: RequestBuilder<Bitmap>
    private lateinit var preview: () -> Unit
    private val panel get() = childFragmentManager.findFragmentById(R.id.verification_panel) as? Panel

    protected fun showPrompt(request: RequestBuilder<Bitmap>, preview: () -> Unit) {
        this.request = request
        this.preview = preview
        if (panel == null) {
            childFragmentManager.beginTransaction().add(R.id.verification_panel, Panel()).commitNow()
        }
    }

    class Panel : ReaderPane("verification") {
        private val host get() = requireParentFragment() as VerificationPrompt
        private var ready = false
        private var submitted = false
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf("code" to R.string.verification_code)

        override fun settings() = mapOf("toolbar" to host.toolbar(true))

        override suspend fun handle(call: MethodCall): Any? {
            when (call.method) {
                "menu" -> if (call.arguments == true) capturePickerBack(host.dialog) else releasePickerBack()
                "item" -> host.sourceAction(call.arguments as Int)
                "image" -> {
                    ready = true
                    val context = requireContext()
                    val width = host.binding.verificationPanel.width.takeIf { it > 0 }
                        ?: resources.displayMetrics.widthPixels
                    val future = host.request.fitCenter().disallowHardwareConfig().submit(width, 100.dpToPx())
                    try {
                        return withContext(IO) {
                            val bytes = ByteArrayOutputStream()
                            future.get().compress(Bitmap.CompressFormat.PNG, 100, bytes)
                            bytes.toByteArray()
                        }
                    } catch (_: ExecutionException) {
                        return context.drawableBytes(R.drawable.image_loading_error)
                    } finally {
                        Glide.with(context.applicationContext).clear(future)
                    }
                }
                "preview" -> host.preview()
                "submit" -> if (!submitted && ready) {
                    submitted = true
                    host.submit(call.arguments as String)
                }
                else -> error("Unknown verification action")
            }
            return null
        }
    }
}
