package com.farfarfun.funread.ui.book.toc

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.view.View
import androidx.fragment.app.activityViewModels
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.ReaderPane
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Bookmark
import com.farfarfun.funread.ui.book.bookmark.editBookmark
import io.flutter.plugin.common.MethodCall
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.launch

class BookmarkFragment : ReaderPane("chapterBookmarks"), TocViewModel.BookmarkCallBack {
    private val model by activityViewModels<TocViewModel>()
    private var results = emptyList<Bookmark>()
    private var ready = false
    private var query: Job? = null

    override val labels = mapOf(
        "bookmark" to R.string.bookmark, "content" to R.string.content, "note" to R.string.note_content
    )

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        model.bookMarkCallBack = this
        model.bookData.observe(viewLifecycleOwner) { upBookmark(null) }
    }

    override fun onDestroyView() {
        query?.cancel()
        ready = false
        if (model.bookMarkCallBack === this) model.bookMarkCallBack = null
        super.onDestroyView()
    }

    override fun upBookmark(searchKey: String?) {
        val book = model.bookData.value ?: return
        query?.cancel()
        query = viewLifecycleOwner.lifecycleScope.launch {
            val dao = appDb.bookmarkDao
            val marks = if (searchKey.isNullOrBlank()) dao.flowByBook(book.name, book.author)
                else dao.flowSearch(book.name, book.author, searchKey)
            marks.catch { AppLog.put("目录界面获取书签数据失败", it) }.collect {
                results = it
                if (ready) channel.invokeMethod("list", entries())
            }
        }
    }

    private fun entries(): Map<String, Any> {
        val current = model.bookData.value?.durChapterIndex ?: 0
        return mapOf(
            "start" to results.indexOfLast { it.chapterIndex < current }.coerceAtLeast(0),
            "items" to results.map { mark ->
                mapOf("time" to mark.time, "chapterName" to mark.chapterName,
                    "bookText" to mark.bookText, "content" to mark.content)
            }
        )
    }

    override suspend fun handle(call: MethodCall): Any? {
        when (call.method) {
            "ready" -> {
                ready = true
                return entries()
            }
            "open" -> {
                val mark = results.firstOrNull { it.time == (call.arguments as Number).toLong() } ?: return null
                requireActivity().run {
                    setResult(Activity.RESULT_OK, Intent().putExtra("index", mark.chapterIndex)
                        .putExtra("chapterPos", mark.chapterPos))
                    finish()
                }
            }
            "save", "delete" -> editBookmark(call)
            else -> error("Unknown bookmark action")
        }
        return null
    }
}
