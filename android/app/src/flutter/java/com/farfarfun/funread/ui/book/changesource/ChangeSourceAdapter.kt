package com.farfarfun.funread.ui.book.changesource

import android.view.View
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.base.readerChannel
import io.flutter.embedding.engine.FlutterEngine
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.drawableBytes
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.dialogs.alert
import io.flutter.plugin.common.MethodCall

internal fun sourceLayout(chapter: Boolean) = R.layout.dialog_change_source

class ChangeSourceAdapter(private val host: SourceDialog) {
    private var books = emptyList<SearchBook>()
    val itemCount get() = books.size
    private val panel get() = host.childFragmentManager.findFragmentById(R.id.change_source_results) as? Results

    fun attach(@Suppress("UNUSED_PARAMETER") view: View) {
        if (panel == null) {
            host.childFragmentManager.beginTransaction().add(R.id.change_source_results, Results()).commitNow()
        }
    }

    fun updatePanel() { panel?.updatePanel() }

    fun setItems(items: List<SearchBook>) {
        books = items.toList()
        refreshCurrent()
    }

    fun refreshCurrent() {
        if (host.isAdded) panel?.refresh()
    }

    private fun snapshot(): List<Map<String, Any>> {
        val details = AppConfig.changeSourceLoadWordCount
        val current = host.oldBookUrl
        return books.map { book ->
            mapOf(
                "url" to book.bookUrl, "source" to book.origin,
                "name" to book.originName, "author" to book.author,
                "last" to book.getDisplayLastChapterTitle(),
                "current" to (book.bookUrl == current),
                "score" to host.getBookScore(book),
                "words" to book.chapterWordCountText.takeIf { details && !it.isNullOrBlank() }.orEmpty(),
                "time" to if (details && book.respondTime >= 0)
                    host.getString(R.string.respondTime, book.respondTime) else ""
            )
        }
    }

    class Results : ReaderPane("changeSource") {
        private val host get() = requireParentFragment() as SourceDialog
        private val adapter get() = host.results
        private var ready = false
        private var showingChapters = false

        private val toc get() = (host as? ChangeChapterSourceDialog)?.tocAdapter

        override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
            super.configureFlutterEngine(flutterEngine)
            if (host.chapterMode) requireContext().readerChannel(
                flutterEngine, lifecycleScope, "chapters", mapOf("success" to R.string.success),
                { mapOf("picker" to true, "volume" to requireContext().getColor(R.color.btn_bg_press)) }
            ) { toc?.handle(it) }
        }

        override val labels = mapOf(
            "hide" to R.string.hide,
            "screen" to R.string.screen, "refresh" to R.string.refresh, "stop" to R.string.stop,
            "manage" to R.string.book_source_manage, "refreshList" to R.string.refresh_list,
            "checkAuthor" to R.string.checkAuthor, "loadWords" to R.string.load_word_count,
            "loadInfo" to R.string.load_info, "loadToc" to R.string.load_toc,
            "group" to R.string.group, "all" to R.string.all_source, "close" to R.string.close,
            "more" to R.string.more_menu, "up" to R.string.go_to_top, "down" to R.string.go_to_bottom,
            "like" to R.string.like_source, "dislike" to R.string.not_like_source,
            "top" to R.string.to_top, "bottom" to R.string.to_bottom, "edit" to R.string.edit_source,
            "disable" to R.string.disable_source, "delete" to R.string.delete_source
        )

        override fun settings() = with(requireContext()) {
            mapOf(
                "chapter" to host.chapterMode,
                "title" to host.heading, "author" to host.viewModel.author,
                "screen" to drawableBytes(R.drawable.ic_screen),
                "refresh" to drawableBytes(R.drawable.ic_refresh_black_24dp),
                "stop" to drawableBytes(R.drawable.ic_stop_black_24dp),
                "praise" to drawableBytes(R.drawable.ic_praise),
                "check" to drawableBytes(R.drawable.ic_check),
                "red" to getColor(R.color.md_red_A200), "lightRed" to getColor(R.color.md_red_100),
                "blue" to getColor(R.color.md_blue_A200), "lightBlue" to getColor(R.color.md_blue_100)
            )
        }

        fun refresh() {
            if (ready) channel.invokeMethod("rows", adapter.snapshot())
        }

        fun updatePanel() {
            if (!ready) return
            val chapters = toc?.state()
            val visible = chapters?.get("visible") == true
            if (visible != showingChapters) {
                showingChapters = visible
                if (visible) capturePickerBack(host.dialog) else releasePickerBack()
            }
            channel.invokeMethod("panel", mapOf(
                "toc" to chapters, "searching" to host.searching, "progress" to host.progress,
                "groups" to host.groups, "group" to AppConfig.searchGroup,
                "checkAuthor" to AppConfig.changeSourceCheckAuthor,
                "loadInfo" to AppConfig.changeSourceLoadInfo, "loadToc" to AppConfig.changeSourceLoadToc,
                "loadWords" to AppConfig.changeSourceLoadWordCount
            ))
        }

        override suspend fun handle(call: MethodCall): Any? {
            if (call.method == "ready") {
                ready = true
                updatePanel()
                return adapter.snapshot()
            }
            if (call.method == "pickerOpened") {
                capturePickerBack(host.dialog)
                return null
            }
            if (call.method == "pickerClosed") {
                if (!showingChapters) releasePickerBack()
                return null
            }
            if (call.method == "hideChapters") {
                (host as? ChangeChapterSourceDialog)?.hideChapters()
                return null
            }
            if (call.method == "command") {
                host.command(requireNotNull(call.argument<String>("key")), call.argument<String>("value").orEmpty())
                return null
            }
            val url = call.argument<String>("url")
            val source = call.argument<String>("source")
            val book = adapter.books.firstOrNull { it.bookUrl == url && it.origin == source } ?: return null
            val actions = adapter.host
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
