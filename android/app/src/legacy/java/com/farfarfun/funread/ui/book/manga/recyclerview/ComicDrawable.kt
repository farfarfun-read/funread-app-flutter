package com.farfarfun.funread.ui.book.manga.recyclerview

import android.content.Context
import android.graphics.Bitmap
import android.graphics.drawable.Drawable
import com.bumptech.glide.RequestBuilder
import com.bumptech.glide.load.Transformation
import com.bumptech.glide.load.engine.DiskCacheStrategy
import com.bumptech.glide.request.RequestOptions
import com.bumptech.glide.request.target.Target.SIZE_ORIGINAL
import com.farfarfun.funread.help.glide.ImageLoader
import com.farfarfun.funread.help.glide.OkHttpModelLoader

/**
 * 加载漫画图片
 */
internal fun loadManga(
    context: Context,
    path: String?,
    loadOnlyWifi: Boolean = false,
    sourceOrigin: String? = null,
    transformation: Transformation<Bitmap>? = null,
): RequestBuilder<Drawable> {
    var options = RequestOptions().set(OkHttpModelLoader.loadOnlyWifiOption, loadOnlyWifi)
        .set(OkHttpModelLoader.mangaOption, true)
    if (sourceOrigin != null) {
        options = options.set(OkHttpModelLoader.sourceOriginOption, sourceOrigin)
    }
    return ImageLoader.load(context, path)
        .apply(options)
        .override(context.resources.displayMetrics.widthPixels, SIZE_ORIGINAL)
        .diskCacheStrategy(DiskCacheStrategy.ALL)
        .skipMemoryCache(true).let {
            if (transformation != null) {
                it.transform(transformation)
            } else {
                it
            }
        }
}
