package com.farfarfun.funread.ui.book.toc

import android.app.Activity.RESULT_OK
import android.content.Intent
import android.os.Bundle
import android.view.View
import androidx.core.content.ContextCompat
import androidx.fragment.app.activityViewModels
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.book.simulatedTotalChapterNum
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.lib.theme.bottomBackground
import com.farfarfun.funread.utils.longToastOnUi
import com.farfarfun.funread.utils.observeEvent
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.util.concurrent.ConcurrentHashMap

class ChapterListFragment : ReaderPane("chapters"), TocViewModel.ChapterListCallBack {
    private val model by activityViewModels<TocViewModel>()
    private val cached = ConcurrentHashMap.newKeySet<String>()
    private var chapters = emptyList<BookChapter>()
    private var query: Job? = null
    private var ready = false
    private var generation = 0
    private var titles = ConcurrentHashMap<String, String>()
    private var header = emptyMap<String, Any>()

    override val labels = mapOf(
        "top" to R.string.go_to_top, "bottom" to R.string.go_to_bottom, "success" to R.string.success
    )

    override fun settings() = mapOf(
        "bar" to bottomBackground,
        "volume" to ContextCompat.getColor(requireContext(), R.color.btn_bg_press)
    )

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        model.chapterListCallBack = this
        model.bookData.observe(viewLifecycleOwner) { book ->
            clearDisplayTitle()
            upChapterList(null)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        observeEvent<Pair<Book, BookChapter>>(EventBus.SAVE_CONTENT) { (book, chapter) ->
            if (book.bookUrl == model.bookData.value?.bookUrl) {
                cached.add(chapter.getFileName())
                if (ready) channel.invokeMethod("cached", chapter.index)
            }
        }
    }

    override fun onDestroyView() {
        query?.cancel()
        ready = false
        if (model.chapterListCallBack === this) model.chapterListCallBack = null
        super.onDestroyView()
    }

    override fun upChapterList(searchKey: String?) {
        val book = model.bookData.value ?: return
        query?.cancel()
        query = viewLifecycleOwner.lifecycleScope.launch {
            val total = book.simulatedTotalChapterNum()
            val list = withContext(IO) {
                if (!book.isLocal) cached.addAll(BookHelp.getChapterFiles(book))
                if (searchKey.isNullOrBlank()) {
                    appDb.bookChapterDao.getChapterList(book.bookUrl, 0, total - 1)
                } else appDb.bookChapterDao.search(book.bookUrl, searchKey, 0, total - 1)
            }
            chapters = list
            val current = book.durChapterIndex
            val before = list.indexOfLast { it.index < current }.coerceAtLeast(0)
            header = mapOf(
                "generation" to ++generation, "current" to current, "start" to before,
                "label" to "${book.durChapterTitle}(${current + 1}/$total)",
                "meta" to ByteArray(list.size) { i ->
                    val c = list[i]
                    when {
                        c.isVolume -> 0
                        !c.tag.isNullOrEmpty() -> 1
                        !c.wordCount.isNullOrEmpty() -> 2
                        else -> 0
                    }
                }
            )
            if (ready) channel.invokeMethod("list", state())
        }
    }

    private fun state() = header + ("words" to AppConfig.tocCountWords)

    override fun clearDisplayTitle() {
        titles = ConcurrentHashMap()
    }

    override fun upAdapter() {
        if (ready) channel.invokeMethod("words", AppConfig.tocCountWords)
    }

    override suspend fun handle(call: MethodCall): Any? {
        if (call.method == "ready") {
            ready = true
            return state()
        }
        if (call.argument<Int>("generation") != generation) return null
        val book = model.bookData.value ?: return null
        val position = call.argument<Int>("position") ?: return null
        val item = chapters.getOrNull(position) ?: return null
        when (call.method) {
            "page" -> {
                val page = chapters.subList(position, minOf(position + 48, chapters.size))
                val display = titles
                return withContext(IO) {
                    val rules = ContentProcessor.get(book.name, book.origin).getTitleReplaceRules()
                    val replace = AppConfig.tocUiUseReplace && book.getUseReplaceRule()
                    page.map { c ->
                        ensureActive()
                        val title = display.getOrPut(c.title) { c.getDisplayTitle(rules, replace) }
                        listOf(c.index, title, c.tag, c.wordCount, c.isVolume, c.isVip && !c.isPay,
                            book.isLocal || c.isVolume || cached.contains(c.getFileName()))
                    }
                }
            }
            "title" -> requireContext().longToastOnUi(titles[item.title] ?: item.title)
            "open" -> requireActivity().run {
                setResult(RESULT_OK, Intent().putExtra("index", item.index)
                    .putExtra("chapterChanged", item.index != book.durChapterIndex))
                finish()
            }
            else -> error("Unknown chapter action")
        }
        return null
    }
}
