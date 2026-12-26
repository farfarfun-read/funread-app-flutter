package com.farfarfun.funread.utils

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import com.farfarfun.funread.api.paperColor
import kotlin.math.roundToInt
import com.farfarfun.funread.model.NativeCore
import java.io.*
import com.farfarfun.funread.api.imageSample


object BitmapUtils {
    fun decodeBitmap(path: String, width: Int, height: Int? = null): Bitmap? =
        FileInputStream(path).use { file ->
            decode(width, height) { BitmapFactory.decodeFileDescriptor(file.fd, null, it) }
        } ?: NativeCore.svgBitmap(null, path, width, height ?: 0)

    fun decodeAssetsBitmap(context: Context, path: String, width: Int, height: Int): Bitmap? =
        decode(width, height) { options ->
            context.assets.open(path).use { BitmapFactory.decodeStream(it, null, options) }
        }

    private inline fun decode(width: Int, height: Int?, read: (BitmapFactory.Options) -> Bitmap?): Bitmap? {
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        read(options)
        options.inSampleSize = imageSample(options.outWidth, options.outHeight, width, height ?: 0)
        options.inJustDecodeBounds = false
        return read(options)
    }

    fun toInputStream(bitmap: Bitmap): InputStream {
        val output = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.JPEG, 90, output)
        return output.toByteArray().inputStream()
    }
}

private fun Bitmap.filtered(w: Int, h: Int, radius: Int): Bitmap {
    val format = config
    require(format == Bitmap.Config.ARGB_8888 || format == Bitmap.Config.ALPHA_8)
    val output = Bitmap.createBitmap(w, h, requireNotNull(format))
    check(NativeCore.filterBitmap(this, output, radius)) { "Cannot filter bitmap pixels" }
    return output
}

fun Bitmap.resizeAndRecycle(newWidth: Int, newHeight: Int): Bitmap =
    filtered(newWidth, newHeight, 0).also { recycle() }

fun Bitmap.stackBlur(radius: Int): Bitmap {
    require(radius in 1..25)
    return filtered(width, height, radius)
}

fun Bitmap.getMeanColor(): Int {
    val samples = IntArray(3000)
    var index = 0
    for (i in 0..99) {
        val x = (i * width / 100f).roundToInt().coerceAtMost(width - 1)
        for (j in 70..99) {
            val y = (j * height / 100f).roundToInt().coerceAtMost(height - 1)
            samples[index++] = getPixel(x, y)
        }
    }
    return paperColor(samples)
}
