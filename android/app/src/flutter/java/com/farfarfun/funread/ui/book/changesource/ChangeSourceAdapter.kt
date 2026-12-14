package com.farfarfun.funread.ui.book.changesource

import android.view.View
import androidx.fragment.app.DialogFragment
import androidx.fragment.app.Fragment
import androidx.recyclerview.widget.RecyclerView
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.dialogs.alert
import io.flutter.plugin.common.MethodCall

class ChangeSourceAdapter(private val host: Fragment, private val actions: SourceActions) {
    private var books = emptyList<SearchBook>()
    val itemCount get() = books.size
    private val panel get() = host.childFragmentManager.findFragmentById(R.id.change_source_results) as? Results

    fun attach(view: RecyclerView) {
        view.visibility = View.GONE
        if (panel == null) {
            host.childFragmentManager.beginTransaction().add(R.id.change_source_results, Results()).commitNow()
        }
    }

    fun scroll(where: String) = panel?.scroll(where)

    fun setItems(items: List<SearchBook>) {
        books = items.toList()
        refreshCurrent()
    }

    fun refreshCurrent() {
        if (host.isAdded) panel?.refresh()
    }

    private fun snapshot(): List<Map<String, Any>> {
        val details = AppConfig.changeSourceLoadWordCount
        val current = actions.oldBookUrl
        return books.map { book ->
            mapOf(
                "url" to book.bookUrl, "source" to book.origin,
                "name" to book.originName, "author" to book.author,
                "last" to book.getDisplayLastChapterTitle(),
                "current" to (book.bookUrl == current),
                "score" to actions.getBookScore(book),
                "words" to book.chapterWordCountText.takeIf { details && !it.isNullOrBlank() }.orEmpty(),
                "time" to if (details && book.respondTime >= 0)
                    host.getString(R.string.respondTime, book.respondTime) else ""
            )
        }
    }

    class Results : ReaderPane("changeSource") {
        private val host get() = requireParentFragment()
        private val adapter get() = (host as SourceActions).results
        private var ready = false

        override val labels = mapOf(
            "like" to R.string.like_source, "dislike" to R.string.not_like_source,
            "top" to R.string.to_top, "bottom" to R.string.to_bottom, "edit" to R.string.edit_source,
            "disable" to R.string.disable_source, "delete" to R.string.delete_source
        )

        override fun settings() = with(requireContext()) {
            mapOf(
                "chapter" to (host is ChangeChapterSourceDialog),
                "praise" to drawableBytes(R.drawable.ic_praise),
                "check" to drawableBytes(R.drawable.ic_check),
                "red" to getColor(R.color.md_red_A200), "lightRed" to getColor(R.color.md_red_100),
                "blue" to getColor(R.color.md_blue_A200), "lightBlue" to getColor(R.color.md_blue_100)
            )
        }

        fun refresh() {
            if (ready) channel.invokeMethod("rows", adapter.snapshot())
        }

        fun scroll(where: String) {
            if (ready) channel.invokeMethod("scroll", where)
        }

        override suspend fun handle(call: MethodCall): Any? {
            if (call.method == "ready") {
                ready = true
                return adapter.snapshot()
            }
            if (call.method == "pickerOpened") {
                capturePickerBack((host as DialogFragment).dialog)
                return null
            }
            if (call.method == "pickerClosed") {
                releasePickerBack()
                return null
            }
            val url = call.argument<String>("url")
            val source = call.argument<String>("source")
            val book = adapter.books.firstOrNull { it.bookUrl == url && it.origin == source } ?: return null
            val actions = adapter.actions
            when (call.method) {
                "select" -> actions.selectSource(book)
                "score" -> actions.setBookScore(book, requireNotNull(call.argument<Int>("score")).also {
                    require(it in -1..1)
                })
                "top" -> actions.topSource(book)
                "bottom" -> actions.bottomSource(book)
                "edit" -> actions.editSource(book)
                "disable" -> actions.disableSource(book)
                "delete" -> if (host is ChangeChapterSourceDialog) {
                    actions.deleteSource(book)
                } else requireContext().alert(R.string.draw) {
                    setMessage(getString(R.string.sure_del) + "\n" + book.originName)
                    noButton()
                    yesButton { actions.deleteSource(book) }
                }
                else -> error("Unknown source action")
            }
            return null
        }
    }
}
