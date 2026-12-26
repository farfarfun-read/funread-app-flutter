package com.farfarfun.funread.ui.book.cache

import android.app.Application
import androidx.lifecycle.MutableLiveData
import androidx.lifecycle.viewModelScope
import com.farfarfun.funread.api.cachedContent
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.help.book.isLocal
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class CacheViewModel(application: Application) : BaseViewModel(application) {
    val upAdapterLiveData = MutableLiveData<String>()
    private var scan: Job? = null
    val cacheChapters = hashMapOf<String, HashSet<String>>()
    private val totals = hashMapOf<String, Int>()

    fun loadCacheFiles(books: List<Book>) {
        scan?.cancel()
        scan = viewModelScope.launch {
            val active = books.mapTo(hashSetOf()) { it.bookUrl }
            cacheChapters.keys.retainAll(active)
            totals.keys.retainAll(active)
            for (book in books) {
                if (book.isLocal) continue
                val url = book.bookUrl
                try {
                    val (total, cached) = withContext(IO) { cachedContent(book) }
                    ensureActive()
                    book.totalChapterNum = total
                    if (cacheChapters[url] != cached || totals[url] != total) {
                        cacheChapters[url] = cached
                        totals[url] = total
                        upAdapterLiveData.value = url
                    }
                } catch (error: Exception) {
                    ensureActive()
                    AppLog.put("读取缓存信息失败 ${book.name}", error)
                }
            }
        }
    }
}
