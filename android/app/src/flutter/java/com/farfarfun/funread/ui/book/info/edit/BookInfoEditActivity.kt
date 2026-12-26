package com.farfarfun.funread.ui.book.info.edit

import android.os.Bundle
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.databinding.FlutterBookInfoEditBinding
import com.farfarfun.funread.help.book.isAudio
import com.farfarfun.funread.help.book.isImage
import com.farfarfun.funread.base.coverSettings
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.base.readerImage
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import io.flutter.plugin.common.MethodCall

class BookInfoEditActivity : BookInfoEditHost<FlutterBookInfoEditBinding>() {
    override val binding by viewBinding(FlutterBookInfoEditBinding::inflate)
    private val editor get() = supportFragmentManager.findFragmentById(R.id.book_edit_body) as? Editor

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        if (editor == null) {
            supportFragmentManager.beginTransaction().add(R.id.book_edit_body, Editor()).commitNow()
        }
        super.onActivityCreated(savedInstanceState)
    }

    private fun snapshot() = viewModel.book?.let {
        mapOf(
            "importingCover" to importingCover,
            "name" to it.name, "author" to it.author, "origin" to it.origin,
            "type" to when {
                it.isImage -> 2
                it.isAudio -> 1
                else -> 0
            },
            "cover" to it.getDisplayCover().orEmpty(), "intro" to it.getDisplayIntro().orEmpty()
        )
    }

    override fun upView(book: Book) {
        editor?.notify("book", snapshot())
    }

    override fun coverLoading(loading: Boolean) {
        editor?.notify("coverLoading", loading)
    }

    override fun coverChangeTo(coverUrl: String) {
        val book = viewModel.book ?: return
        book.customCoverUrl = coverUrl
        editor?.notify("cover", mapOf("url" to coverUrl, "preview" to book.getDisplayCover()))
    }

    class Editor : ReaderPane("editBook") {
        override fun shouldAttachEngineToActivity() = true

        private val host get() = requireActivity() as BookInfoEditActivity
        private var ready = false
        override val labels = mapOf(
            "title" to R.string.book_info_edit, "save" to R.string.action_save,
            "name" to R.string.book_name, "author" to R.string.author,
            "cover" to R.string.cover_path, "type" to R.string.book_type,
            "choose" to R.string.select_local_image, "change" to R.string.change_cover_source,
            "refresh" to R.string.refresh_cover, "intro" to R.string.book_intro,
            "image" to R.string.img_cover
        )
        override fun settings() = mapOf(
            "save" to requireContext().drawableBytes(R.drawable.ic_save),
            "types" to resources.getStringArray(R.array.book_type).toList(),
            "background" to requireContext().getColor(R.color.background)
        )


        fun notify(method: String, data: Any?) {
            if (ready) channel.invokeMethod(method, data)
        }

        override suspend fun handle(call: MethodCall): Any? {
            if (call.method == "artwork") return requireContext().coverSettings(90)
            if (call.method == "preview") {
                val current = host.viewModel.book ?: return null
                val path = current.getDisplayCover()
                if (path.isNullOrEmpty() || path != call.arguments) return null
                return requireContext().readerImage(current.origin, path, 90, 126)
            }
            when (call.method) {
                "ready" -> {
                    ready = true
                    return host.snapshot()
                }
                "back" -> host.finish()
                "save" -> host.save(call.argument<String>("name")!!, call.argument<String>("author")!!,
                    call.argument<Int>("type")!!, call.argument<String>("cover")!!, call.argument<String>("intro")!!)
                "choose" -> host.selectImage()
                "change" -> host.changeCover()
                "refresh" -> if (!host.importingCover) host.coverChangeTo(call.arguments as String)
                else -> error("Unknown edit action")
            }
            return null
        }
    }
}
