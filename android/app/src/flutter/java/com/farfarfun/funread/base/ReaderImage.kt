package com.farfarfun.funread.base

import android.content.Context
import android.graphics.Bitmap
import androidx.appcompat.content.res.AppCompatResources
import androidx.core.graphics.drawable.toBitmap
import com.bumptech.glide.Glide
import com.bumptech.glide.request.RequestOptions
import com.farfarfun.funread.help.glide.ImageLoader
import com.farfarfun.funread.help.glide.OkHttpModelLoader
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream

internal suspend fun Context.readerImage(
    origin: String, path: String?, width: Int, height: Int
): ByteArray = withContext(IO) {
    val scale = resources.displayMetrics.density
    val future = ImageLoader.loadBitmap(applicationContext, path)
        .apply(RequestOptions().set(OkHttpModelLoader.sourceOriginOption, origin))
        .centerCrop().submit((width * scale).toInt(), (height * scale).toInt())
    try {
        val bytes = ByteArrayOutputStream()
        future.get().compress(Bitmap.CompressFormat.PNG, 100, bytes)
        bytes.toByteArray()
    } finally {
        Glide.with(applicationContext).clear(future)
    }
}

internal fun Context.drawableBytes(id: Int): ByteArray {
    val icon = requireNotNull(AppCompatResources.getDrawable(this, id))
    val output = ByteArrayOutputStream()
    icon.toBitmap().compress(Bitmap.CompressFormat.PNG, 100, output)
    return output.toByteArray()
}
