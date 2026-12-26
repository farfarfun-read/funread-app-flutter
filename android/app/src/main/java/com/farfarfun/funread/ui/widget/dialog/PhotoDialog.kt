package com.farfarfun.funread.ui.widget.dialog

import android.content.Context
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import androidx.appcompat.content.res.AppCompatResources
import com.bumptech.glide.Glide
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.readerBytes
import com.farfarfun.funread.ui.widget.image.PhotoView
import io.flutter.embedding.android.RenderMode
import io.flutter.embedding.android.TransparencyMode
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.runInterruptible
import kotlinx.coroutines.withContext
import java.util.concurrent.ExecutionException
import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import com.bumptech.glide.load.engine.DiskCacheStrategy
import com.bumptech.glide.load.resource.bitmap.DownsampleStrategy
import com.bumptech.glide.request.RequestOptions
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.glide.ImageLoader
import com.farfarfun.funread.help.glide.OkHttpModelLoader
import com.farfarfun.funread.model.BookCover
import com.farfarfun.funread.model.ImageProvider
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.utils.setLayout

/**
 * 显示图片
 */
class PhotoDialog() : BaseDialogFragment(R.layout.dialog_photo_view) {

    constructor(src: String, sourceOrigin: String? = null) : this() {
        arguments = Bundle().apply {
            putString("src", src)
            putString("sourceOrigin", sourceOrigin)
        }
    }

    override fun onStart() {
        super.onStart()
        setLayout(1f, ViewGroup.LayoutParams.MATCH_PARENT)
    }

    override fun onFragmentCreated(view: View, savedInstanceState: Bundle?) {
        if (childFragmentManager.findFragmentById(R.id.photo_view) == null) {
            childFragmentManager.beginTransaction().add(R.id.photo_view, PhotoPanel()).commitNow()
        }
    }

    class PhotoPanel : ReaderPane("photo") {
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf("preview" to R.string.preview_image_by_click)
        // Composite the image directly instead of sampling an intermediate TextureView again.
        override fun getRenderMode() = RenderMode.surface
        override fun getTransparencyMode() = TransparencyMode.transparent

        override suspend fun handle(call: MethodCall): Any {
            require(call.method == "image")
            val host = requireParentFragment()
            val photo = host.requireView().findViewById<PhotoView>(R.id.photo_view)
            val args = host.requireArguments()
            val context = requireContext().applicationContext
            val data = withContext(IO) {
                load(context, requireNotNull(args.getString("src")), args.getString("sourceOrigin"))
            }
            check(host.view?.findViewById<PhotoView>(R.id.photo_view) === photo && view != null)
            photo.onMatrix = { channel.invokeMethod("matrix", it) }
            photo.setPhotoSize(data.width, data.height)
            return mapOf("width" to data.width, "height" to data.height, "bytes" to data.bytes)
        }

        private class Photo(drawable: Drawable) {
            val width = drawable.intrinsicWidth
            val height = drawable.intrinsicHeight
            val bytes = drawable.readerBytes()
        }

        private suspend fun load(context: Context, src: String, origin: String?): Photo {
            ImageProvider.get(src)?.takeUnless { it.isRecycled }?.let {
                return Photo(BitmapDrawable(context.resources, it))
            }
            val file = ReadBook.book?.let { BookHelp.getImage(it, src) }?.takeIf { it.exists() }
            val request = if (file != null) {
                ImageLoader.load(context, file).diskCacheStrategy(DiskCacheStrategy.NONE)
            } else {
                ImageLoader.load(context, src).also {
                    if (origin != null) it.apply(RequestOptions().set(OkHttpModelLoader.sourceOriginOption, origin))
                }
            }
            val target = request.disallowHardwareConfig().dontTransform().downsample(DownsampleStrategy.NONE).submit()
            return try {
                Photo(runInterruptible { target.get() })
            } catch (_: ExecutionException) {
                Photo(if (file == null) BookCover.defaultDrawable
                    else requireNotNull(AppCompatResources.getDrawable(context, R.drawable.image_loading_error)))
            } finally {
                Glide.with(context).clear(target)
            }
        }
    }
}
