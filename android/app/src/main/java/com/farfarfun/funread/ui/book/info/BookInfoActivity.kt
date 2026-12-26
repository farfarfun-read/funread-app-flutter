package com.farfarfun.funread.ui.book.info

import android.content.res.Configuration
import android.os.Bundle
import androidx.appcompat.widget.PopupMenu
import androidx.core.content.ContextCompat
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.databinding.FlutterBookInfoBinding
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.book.isWebFile
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.model.BookCover
import com.farfarfun.funread.base.coverSettings
import com.farfarfun.funread.base.readerImage
import com.farfarfun.funread.utils.ConvertUtils
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import io.flutter.embedding.android.TransparencyMode
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class BookInfoActivity : BookInfoHost<FlutterBookInfoBinding>() {
    override val binding by viewBinding(FlutterBookInfoBinding::inflate)
    private var toc: String? = null
    private var group = ""
    private var kinds = emptyList<String>()
    private var groupRequest = 0

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        if (supportFragmentManager.findFragmentById(R.id.book_info_body) == null) {
            supportFragmentManager.beginTransaction().add(R.id.book_info_body, Details()).commitNow()
        }
        super.onActivityCreated(savedInstanceState)
    }

    private fun snapshot(): Map<String, Any?> {
        val current = book
        return mapOf(
            "name" to (current?.name ?: getString(R.string.book_name)),
            "author" to current?.author,
            "by" to current?.let { getString(R.string.author_show, it.getRealAuthor()) }.orEmpty(),
            "origin" to current?.origin,
            "from" to current?.let { getString(R.string.origin_show, it.originName) }.orEmpty(),
            "latest" to current?.let { getString(R.string.lasted_show, it.latestChapterTitle) }.orEmpty(),
            "cover" to current?.getDisplayCover(),
            "intro" to (current?.getDisplayIntro() ?: getString(R.string.book_intro)),
            "shelf" to viewModel.inBookshelf, "group" to group, "kinds" to kinds,
            "webFile" to (current?.isWebFile == true),
            "toc" to (toc ?: getString(R.string.toc_s, getString(R.string.loading)))
        )
    }

    private fun update() {
        (supportFragmentManager.findFragmentById(R.id.book_info_body) as? Details)?.update(snapshot())
    }

    override fun showBook(book: Book) {
        group = ""
        kinds = book.getKindList()
        showCover(book)
        upTvBookshelf()
        upGroup(book.group)
        if (book.isLocal) lifecycleScope.launch {
            val size = withContext(IO) { FileDoc.fromFile(book.bookUrl).size }
            if (this@BookInfoActivity.book === book && size > 0) {
                kinds = book.getKindList() + ConvertUtils.formatFileSize(size)
                update()
            }
        }
    }

    override fun showCover(book: Book) {
        if (!AppConfig.isEInkMode) {
            BookCover.loadBlur(this, book.getDisplayCover(), false, book.origin).into(binding.bgBook)
        }
        update()
    }

    override fun upLoading(isLoading: Boolean, chapterList: List<BookChapter>?) {
        toc = getString(R.string.toc_s, when {
            isLoading -> getString(R.string.loading)
            chapterList.isNullOrEmpty() -> getString(R.string.error_load_toc)
            else -> book?.durChapterTitle
        })
        update()
    }

    override fun upTvBookshelf() {
        update()
    }

    override fun upGroup(groupId: Long) {
        val request = ++groupRequest
        viewModel.loadGroup(groupId) {
            if (request != groupRequest) return@loadGroup
            val empty = if (book?.isLocal == true) R.string.local_no_group else R.string.no_group
            group = getString(R.string.group_s, it?.ifEmpty { null } ?: getString(empty))
            update()
        }
    }

    class Details : ReaderPane("info") {
        private val host get() = requireActivity() as BookInfoActivity
        private var ready = false
        private val actions by lazy {
            PopupMenu(host, host.window.decorView).apply { inflate(R.menu.book_info) }.menu
        }

        private fun menu() = actions.also { host.prepareBookActions(it) }

        private fun items(): List<Map<String, Any>> {
            val menu = menu()
            return (0 until menu.size()).map { menu.getItem(it) }.filter { it.isVisible && it.isEnabled }.map {
                mapOf("id" to it.itemId, "title" to it.title.toString(),
                    "checkable" to it.isCheckable, "checked" to it.isChecked)
            }
        }
        override val labels = mapOf(
            "title" to R.string.book_info, "edit" to R.string.edit, "share" to R.string.share,
            "overflow" to androidx.appcompat.R.string.abc_action_menu_overflow_description,
            "cover" to R.string.img_cover, "toc" to R.string.view_toc,
            "source" to R.string.change_origin, "group" to R.string.change_group,
            "read" to R.string.reading, "add" to R.string.add_to_bookshelf,
            "remove" to R.string.remove_from_bookshelf
        )

        override fun getTransparencyMode() = TransparencyMode.transparent
        override fun shouldAttachEngineToActivity() = true


        override fun settings() = mapOf(
            "edit" to R.id.menu_edit, "share" to R.id.menu_share_it,
            "landscape" to (resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE),
            "summary" to ContextCompat.getColor(host, R.color.tv_text_summary),
            "bottom" to host.bottomBackground,
            "icons" to mapOf(
                "edit" to R.drawable.ic_edit, "share" to R.drawable.ic_share,
                "author" to R.drawable.ic_author, "origin" to R.drawable.ic_web_outline,
                "latest" to R.drawable.ic_book_last, "group" to R.drawable.ic_groups,
                "toc" to R.drawable.ic_folder_open
            ).mapValues { host.drawableBytes(it.value) }
        )

        override suspend fun handle(call: MethodCall): Any? {
            if (call.method == "artwork") return requireContext().coverSettings(130)
            if (call.method == "preview") {
                val current = host.book ?: return null
                val path = current.getDisplayCover()
                if (path.isNullOrEmpty() || path != call.arguments) return null
                return requireContext().readerImage(current.origin, path, 130, 182)
            }
            if (call.method == "ready") {
                ready = true
                return host.snapshot()
            }
            when (call.method) {
                "back" -> host.finish()
                "menu" -> return items()
                "item" -> {
                    val item = menu().findItem(call.arguments as? Int ?: return null) ?: return null
                    if (item.isVisible && item.isEnabled) host.onCompatOptionsItemSelected(item)
                }
                else -> host.detailAction(call.method)
            }
            return null
        }

        fun update(data: Map<String, Any?>) {
            if (ready && isAdded) channel.invokeMethod("update", data)
        }
    }
}
