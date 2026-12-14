package com.farfarfun.funread.ui.font

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.text.StaticLayout
import android.text.TextPaint
import android.util.TypedValue
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.getCompatColor
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream

class FontAdapter : ReaderPane("fonts") {
    companion object {
        val layout = R.layout.dialog_flutter_content
        fun attach(dialog: FontSelectDialog, current: String): FontAdapter {
            val manager = dialog.childFragmentManager
            val panel = manager.findFragmentById(R.id.dialog_flutter_content) as? FontAdapter
                ?: FontAdapter().also {
                    manager.beginTransaction().add(R.id.dialog_flutter_content, it).commitNow()
                }
            panel.current = fontName(current)
            return panel
        }
    }

    private val host get() = requireParentFragment() as FontSelectDialog
    private var current: String? = null
    private var revision = 0
    private var files = emptyList<FileDoc>()

    override fun shouldAttachEngineToActivity() = false
    override val labels = mapOf(
        "title" to R.string.select_font, "default" to R.string.default_font,
        "system" to R.string.system_typeface, "folder" to R.string.other_folder
    )

    private fun rows() = mapOf(
        "revision" to revision, "names" to files.map { it.name }, "current" to current.orEmpty()
    )

    fun setItems(items: List<FileDoc>) {
        files = items
        revision++
        if (view != null) channel.invokeMethod("rows", rows())
    }

    override fun settings() = rows() + mapOf(
        "families" to resources.getStringArray(R.array.system_typefaces).toList(),
        "check" to requireContext().drawableBytes(R.drawable.ic_check)
    )

    override suspend fun handle(call: MethodCall): Any? {
        when (call.method) {
            "folder" -> host.openFolder()
            "system" -> host.selectSystem(call.arguments as Int)
            "select", "preview" -> {
                if (call.argument<Int>("revision") != revision) return null
                val item = files.getOrNull(call.argument<Int>("index") ?: return null) ?: return null
                if (call.method == "select") host.onFontSelect(item)
                else return preview(item, call.argument<Int>("width") ?: return null)
            }
        }
        return null
    }

    // Keep the platform font fallback and URI permission boundary. Send only the rendered name.
    private suspend fun preview(file: FileDoc, width: Int): ByteArray? {
        val context = requireContext()
        val metrics = resources.displayMetrics
        if (width !in 1..metrics.widthPixels) return null
        val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = context.getCompatColor(R.color.primaryText)
            textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 14f, metrics)
        }
        return withContext(Dispatchers.IO) {
            paint.typeface = context.fontPreview(file) ?: return@withContext null
            val lines = StaticLayout.Builder.obtain(file.name, 0, file.name.length, paint, width).build()
            if (lines.height !in 1..metrics.heightPixels) return@withContext null
            val bitmap = Bitmap.createBitmap(width, lines.height, Bitmap.Config.ARGB_8888)
            try {
                lines.draw(Canvas(bitmap))
                val bytes = ByteArrayOutputStream()
                bitmap.compress(Bitmap.CompressFormat.PNG, 100, bytes)
                bytes.toByteArray()
            } finally {
                bitmap.recycle()
            }
        }
    }
}
