package com.farfarfun.funread.ui.book.toc

import android.app.Activity.RESULT_OK
import android.content.Intent
import android.os.Bundle
import android.view.View
import androidx.fragment.app.activityViewModels
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.api.TocBookmarks
import com.farfarfun.funread.api.TocRows
import com.farfarfun.funread.api.tocBookmarks
import com.farfarfun.funread.api.tocSettings
import com.farfarfun.funread.api.toggleTocReplace
import com.farfarfun.funread.api.toggleTocWords
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.base.readerChannel
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.databinding.ActivityChapterListBinding
import com.farfarfun.funread.help.book.isLocalTxt
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.ui.about.AppLogDialog
import com.farfarfun.funread.ui.book.bookmark.editBookmark
import com.farfarfun.funread.ui.book.toc.rule.TxtTocRuleDialog
import com.farfarfun.funread.utils.longToastOnUi
import com.farfarfun.funread.utils.observeEvent
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class TocActivity : TocHost<ActivityChapterListBinding>() {
    override val binding by viewBinding(ActivityChapterListBinding::inflate)

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        super.onActivityCreated(savedInstanceState)
        if (supportFragmentManager.findFragmentById(R.id.toc_body) == null) {
            supportFragmentManager.beginTransaction().add(R.id.toc_body, Panel()).commitNow()
        }
    }

    class Panel : ReaderPane("toc") {
        private val model by activityViewModels<TocViewModel>()
        private val host get() = requireActivity() as TocActivity
        private lateinit var chapters: MethodChannel
        private lateinit var bookmarks: MethodChannel
        private var ready = false
        private var chaptersReady = false
        private var bookmarksReady = false
        private var query: Job? = null
        private var subscription: Job? = null
        private var rows: TocRows? = null
        private var marks: TocBookmarks? = null
        private var generation = 0
        private var chapterFilter = ""
        private var bookmarkFilter = ""

        override fun shouldAttachEngineToActivity() = true
        override val labels = mapOf(
            "chapters" to R.string.chapter_list, "bookmarks" to R.string.bookmark,
            "search" to R.string.search, "clear" to R.string.clear, "more" to R.string.more_menu,
            "rule" to R.string.txt_toc_rule, "split" to R.string.split_long_chapter,
            "reverse" to R.string.reverse_toc, "replace" to R.string.use_replace,
            "words" to R.string.load_word_count, "export" to R.string.export,
            "markdown" to R.string.export_md, "log" to R.string.log
        )

        override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
            super.configureFlutterEngine(flutterEngine)
            chapters = requireContext().readerChannel(flutterEngine, lifecycleScope, "chapters",
                mapOf("top" to R.string.go_to_top, "bottom" to R.string.go_to_bottom, "success" to R.string.success),
                { mapOf("bar" to bottomBackground, "volume" to requireContext().getColor(R.color.btn_bg_press)) },
                ::chapterAction)
            bookmarks = requireContext().readerChannel(flutterEngine, lifecycleScope, "chapterBookmarks",
                mapOf("bookmark" to R.string.bookmark, "content" to R.string.content, "note" to R.string.note_content),
                handle = ::bookmarkAction)
        }

        override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
            chapters.setMethodCallHandler(null)
            bookmarks.setMethodCallHandler(null)
            super.cleanUpFlutterEngine(flutterEngine)
        }

        override fun onCreate(savedInstanceState: Bundle?) {
            super.onCreate(savedInstanceState)
            observeEvent<Pair<Book, BookChapter>>(EventBus.SAVE_CONTENT) { (book, chapter) ->
                if (chaptersReady && book.bookUrl == model.bookData.value?.bookUrl) {
                    rows?.cachePosition(chapter)?.let { chapters.invokeMethod("cached", it) }
                }
            }
        }

        override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
            super.onViewCreated(view, savedInstanceState)
            model.bookData.observe(viewLifecycleOwner) { book ->
                if (ready) channel.invokeMethod("settings", tocSettings(book))
                loadChapters(book)
                loadBookmarks(book)
            }
        }

        override fun onDestroyView() {
            ready = false
            chaptersReady = false
            bookmarksReady = false
            super.onDestroyView()
        }

        private fun loadChapters(book: Book) {
            query?.cancel()
            val filter = chapterFilter
            val version = ++generation
            rows = null
            query = viewLifecycleOwner.lifecycleScope.launch {
                try {
                    val result = withContext(IO) { TocRows(book, filter) }
                    rows = result
                    if (chaptersReady) chapters.invokeMethod("list", result.header(version))
                } catch (error: Exception) {
                    ensureActive()
                    AppLog.put("获取目录失败", error, true)
                }
            }
        }

        private fun loadBookmarks(book: Book) {
            subscription?.cancel()
            marks = null
            subscription = viewLifecycleOwner.lifecycleScope.launch {
                tocBookmarks(book, bookmarkFilter).catch { AppLog.put("目录界面获取书签数据失败", it, true) }
                    .collect {
                        marks = it
                        if (bookmarksReady) bookmarks.invokeMethod("list", it.snapshot)
                    }
            }
        }

        override suspend fun handle(call: MethodCall): Any? {
            val book = model.bookData.value
            when (call.method) {
                "ready" -> ready = true
                "back" -> host.finish()
                "log" -> host.showDialogFragment<AppLogDialog>()
                "search" -> {
                    val text = requireNotNull(call.argument<String>("query"))
                    if (requireNotNull(call.argument<Boolean>("bookmarks"))) {
                        bookmarkFilter = text
                        if (book != null) loadBookmarks(book)
                    } else {
                        chapterFilter = text
                        if (book != null) loadChapters(book)
                    }
                }
                "words" -> {
                    val enabled = toggleTocWords()
                    if (chaptersReady) chapters.invokeMethod("words", enabled)
                }
                "replace" -> {
                    toggleTocReplace()
                    if (book != null) loadChapters(book)
                }
                "rule" -> if (book?.isLocalTxt == true) host.showDialogFragment(TxtTocRuleDialog(book.tocUrl))
                "split" -> if (book?.isLocalTxt == true) model.changeRule(split = !book.getSplitLongChapter())
                "reverse" -> model.reverseToc()
                "export", "markdown" -> if (book != null) host.export(call.method == "markdown")
                else -> error("Unknown table of contents action")
            }
            return tocSettings(book)
        }

        private suspend fun chapterAction(call: MethodCall): Any? {
            if (call.method == "ready") {
                chaptersReady = true
                return rows?.header(generation)
            }
            val list = rows ?: return null
            if (call.argument<Int>("generation") != generation) return null
            val position = call.argument<Int>("position") ?: return null
            val index = list.index(position) ?: return null
            when (call.method) {
                "page" -> return list.page(position)
                "title" -> list.title(position)?.let { requireContext().longToastOnUi(it) }
                "open" -> {
                    if (model.loading.value == true) return null
                    val current = list.isCurrent(position)
                    if (rows !== list || !isAdded || model.loading.value == true) return null
                    if (!current) {
                        model.bookData.value?.let(::loadChapters)
                        return null
                    }
                    host.setResult(RESULT_OK, Intent().putExtra("index", index)
                        .putExtra("chapterChanged", index != model.bookData.value?.durChapterIndex))
                    host.finish()
                }
                else -> error("Unknown chapter action")
            }
            return null
        }

        private suspend fun bookmarkAction(call: MethodCall): Any? {
            when (call.method) {
                "ready" -> {
                    bookmarksReady = true
                    return marks?.snapshot ?: mapOf("start" to 0, "items" to emptyList<Any>())
                }
                "open" -> {
                    val id = (call.arguments as Number).toLong()
                    val mark = marks?.rows?.firstOrNull { it.time == id } ?: return null
                    host.setResult(RESULT_OK, Intent().putExtra("index", mark.chapterIndex)
                        .putExtra("chapterPos", mark.chapterPos))
                    host.finish()
                }
                "save", "delete" -> {
                    val id = requireNotNull(call.argument<Number>("time")).toLong()
                    check(marks?.rows?.any { it.time == id } == true) { "书签已变更" }
                    editBookmark(call)
                }
                else -> error("Unknown bookmark action")
            }
            return null
        }
    }
}
