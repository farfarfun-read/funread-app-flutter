package com.farfarfun.funread.ui.widget.dialog

import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.png
import com.farfarfun.funread.api.Artwork
import androidx.core.graphics.drawable.toBitmap
import kotlinx.coroutines.CancellationException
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
class PhotoDialog() : BaseDialogFragment(paneId = R.id.photo_view) {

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
        attachPanel { PhotoPanel() }
    }

    class PhotoPanel : ReaderPane("photo") {
        override fun shouldAttachEngineToActivity() = false
        override val labels = mapOf("preview" to R.string.preview_image_by_click)
        override fun getTransparencyMode() = TransparencyMode.transparent

        override suspend fun handle(call: MethodCall): ByteArray {
            require(call.method == "image" || call.method == "decode")
            val host = requireParentFragment()
            val container = host.requireView()
            val args = host.requireArguments()
            val context = requireContext().applicationContext
            val src = requireNotNull(args.getString("src"))
            val data = withContext(IO) {
                if (call.method == "image") {
                    ImageProvider.get(src)?.takeUnless { it.isRecycled }?.let { return@withContext it.png() }
                }
                val file = ReadBook.book?.let { BookHelp.getImage(it, src) }?.takeIf { it.exists() }
                try {
                    if (call.method == "image") file?.readBytes() ?: Artwork.bytes(src, args.getString("sourceOrigin"))
                    else Artwork.bitmap(call.arguments as ByteArray).png()
                } catch (e: CancellationException) {
                    throw e
                } catch (_: Exception) {
                    val fallback = if (file == null) BookCover.defaultDrawable
                        else requireNotNull(context.getDrawable(R.drawable.image_loading_error))
                    fallback.toBitmap().png()
                }
            }
            check(host.view === container && view != null)
            return data
        }
    }
}
