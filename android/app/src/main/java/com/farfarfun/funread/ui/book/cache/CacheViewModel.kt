package com.farfarfun.funread.ui.book.cache

import android.app.Application
import androidx.lifecycle.MutableLiveData
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.utils.sendValue
import kotlinx.coroutines.ensureActive
import kotlin.collections.set


class CacheViewModel(application: Application) : BaseViewModel(application) {
    val upAdapterLiveData = MutableLiveData<String>()

    private var loadChapterCoroutine: Coroutine<Unit>? = null
    val cacheChapters = hashMapOf<String, HashSet<String>>()

    fun loadCacheFiles(books: List<Book>) {
        loadChapterCoroutine?.cancel()
        loadChapterCoroutine = execute {
            books.forEach { book ->
                if (!book.isLocal && !cacheChapters.contains(book.bookUrl)) {
                    val chapterCaches = hashSetOf<String>()
                    val cacheNames = BookHelp.getChapterFiles(book)
                    if (cacheNames.isNotEmpty()) {
                        val chapters = appDb.bookChapterDao.getChapterList(book.bookUrl)
                        book.totalChapterNum = chapters.size
                        val cached = if (NativeCore.available) NativeCore.cachedChapters(
                            cacheNames.toTypedArray(),
                            Array(chapters.size) { chapters[it].getFileName() },
                            ByteArray(chapters.size) { if (chapters[it].isVolume) 1 else 0 }
                        ) else null
                        if (cached != null) {
                            cached.mapTo(chapterCaches) { chapters[it].url }
                        } else {
                            chapters.filter { it.isVolume || it.getFileName() in cacheNames }
                                .mapTo(chapterCaches) { it.url }
                        }
                    }
                    cacheChapters[book.bookUrl] = chapterCaches
                    upAdapterLiveData.sendValue(book.bookUrl)
                }
                ensureActive()
            }
        }
    }

}
