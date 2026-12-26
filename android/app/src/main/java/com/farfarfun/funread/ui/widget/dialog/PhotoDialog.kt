package com.farfarfun.funread.ui.widget.dialog

import android.content.Context
import android.graphics.drawable.Drawable
import androidx.appcompat.content.res.AppCompatResources
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.isGif
import com.farfarfun.funread.base.png
import com.farfarfun.funread.api.Artwork
import android.graphics.Bitmap
import androidx.core.graphics.drawable.toBitmap
import kotlinx.coroutines.CancellationException
import io.flutter.embedding.android.RenderMode
import io.flutter.embedding.android.TransparencyMode
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.withContext
import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseDialogFragment
import com.farfarfun.funread.help.book.BookHelp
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
            val container = host.requireView()
            val args = host.requireArguments()
            val context = requireContext().applicationContext
            val data = withContext(IO) {
                load(context, requireNotNull(args.getString("src")), args.getString("sourceOrigin"))
            }
            check(host.view === container && view != null)
            return mapOf("width" to data.width, "height" to data.height, "bytes" to data.bytes)
        }

        private class Photo(val width: Int, val height: Int, val bytes: ByteArray) {
            constructor(image: Bitmap) : this(image.width, image.height, image.png())
            constructor(image: Drawable) : this(image.toBitmap())
        }

        private suspend fun load(context: Context, src: String, origin: String?): Photo {
            ImageProvider.get(src)?.takeUnless { it.isRecycled }?.let { return Photo(it) }
            val file = ReadBook.book?.let { BookHelp.getImage(it, src) }?.takeIf { it.exists() }
            return try {
                val data = file?.readBytes() ?: Artwork.bytes(src, origin)
                val image = Artwork.bitmap(data)
                if (data.isGif()) Photo(image.width, image.height, data) else Photo(image)
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                Photo(if (file == null) BookCover.defaultDrawable
                    else requireNotNull(AppCompatResources.getDrawable(context, R.drawable.image_loading_error)))
            }
        }
    }
}
