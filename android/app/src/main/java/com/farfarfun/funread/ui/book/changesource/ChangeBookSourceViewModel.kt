package com.farfarfun.funread.ui.book.changesource

import android.app.Application
import android.os.Bundle
import androidx.annotation.CallSuper
import androidx.lifecycle.MutableLiveData
import androidx.lifecycle.viewModelScope
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.AppConst
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.AppPattern
import com.farfarfun.funread.data.appDb
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.data.entities.SearchBook
import com.farfarfun.funread.exception.NoStackTraceException
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.ContentProcessor
import com.farfarfun.funread.api.SourceCatalog
import com.farfarfun.funread.api.SourceLookup
import kotlinx.coroutines.plus
import kotlinx.coroutines.flow.asFlow
import com.farfarfun.funread.help.book.releaseHtmlData
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.help.config.SourceConfig
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.help.source.SourceHelp
import com.farfarfun.funread.model.webBook.WebBook
import com.farfarfun.funread.utils.internString
import com.farfarfun.funread.utils.mapParallel
import com.farfarfun.funread.utils.mapParallelSafe
import com.farfarfun.funread.utils.onEachIndexed
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.withTimeout
import java.util.Collections

@Suppress("MemberVisibilityCanBePrivate")
open class ChangeBookSourceViewModel(application: Application) : BaseViewModel(application) {
    private val threadCount = AppConfig.threadCount.coerceIn(1, AppConst.MAX_THREAD)
    val searchStateData = MutableLiveData<Boolean>()
    var searchFinishCallback: ((isEmpty: Boolean) -> Unit)? = null
    var name: String = ""
    var author: String = ""
    private var fromReadBookActivity = false
    private var oldBook: Book? = null
    @Volatile private var screenKey = ""
    @Volatile var totalSourceCount = 0
        private set
    private val lookup = SourceLookup(viewModelScope + IO.limitedParallelism(threadCount), searchStateData::postValue)
    private val searchBooks = Collections.synchronizedList(arrayListOf<SearchBook>())
    @Volatile internal var catalog = SourceCatalog()
        private set
    private val _changeSourceProgress = MutableStateFlow(0 to "")
    val changeSourceProgress = _changeSourceProgress.asStateFlow()
    private val contentProcessor by lazy {
        oldBook?.let { ContentProcessor.get(it) }
    }
    private val updates = MutableStateFlow(0L)
    private fun changed() = updates.update { it + 1 }

    val searchDataFlow = updates.onStart {
        if (!lookup.active && refresh()) startSearch()
    }.map {
        val books = synchronized(searchBooks) { searchBooks.toList() }
        runCatching { candidateOrder(books, AppConfig.changeSourceLoadWordCount) }
            .onFailure { AppLog.put("换源排序出错\n${it.localizedMessage}", it) }
            .getOrDefault(books)
    }.flowOn(IO)

    private suspend fun publish(book: SearchBook) {
        currentCoroutineContext().ensureActive()
        book.releaseHtmlData()
        appDb.searchBookDao.insert(book)
        currentCoroutineContext().ensureActive()
        append(book)
    }

    @Synchronized
    private fun append(book: SearchBook) {
        if (screenKey.isNotEmpty()) {
            refresh()
            return
        }
        synchronized(searchBooks) {
            searchBooks.removeAll { it.bookUrl == book.bookUrl }
            searchBooks.add(book)
        }
        changed()
    }

    @CallSuper
    open fun initData(arguments: Bundle?, book: Book?, fromReadBookActivity: Boolean) {
        arguments?.let { bundle ->
            bundle.getString("name")?.let {
                name = it
            }
            bundle.getString("author")?.let {
                author = AppPattern.stripCredit(it, author = true)
            }
            this.fromReadBookActivity = fromReadBookActivity
            oldBook = book
        }
    }

    @Synchronized
    fun refresh(): Boolean {
        val key = screenKey
        val rows = getDbSearchBooks(key)
        if (screenKey != key) return false
        synchronized(searchBooks) {
            searchBooks.clear()
            searchBooks.addAll(rows)
        }
        changed()
        return rows.isEmpty()
    }

    fun startSearch(origin: String? = null) {
        lookup.start {
            try {
                catalog = SourceCatalog()
                _changeSourceProgress.value = 0 to ""
                val dao = appDb.bookSourceDao
                val sources = if (origin != null) {
                    val source = dao.getBookSourcePart(origin) ?: return@start
                    searchBooks.removeIf { it.origin == origin }
                    listOf(source)
                } else {
                    val old = synchronized(searchBooks) {
                        searchBooks.toTypedArray().also { searchBooks.clear() }
                    }
                    if (old.isNotEmpty()) appDb.searchBookDao.delete(*old)
                    val group = AppConfig.searchGroup
                    if (group.isBlank()) dao.allEnabledPart
                    else dao.getEnabledPartByGroup(group).ifEmpty {
                        ensureActive()
                        AppConfig.searchGroup = ""
                        dao.allEnabledPart
                    }
                }
                totalSourceCount = sources.size
                changed()
                flow {
                    for (part in sources) part.getBookSource()?.let { emit(it) }
                }.mapParallel(threadCount) {
                    try {
                        withTimeout(60000L) { search(it) }
                    } catch (_: Exception) {
                        currentCoroutineContext().ensureActive()
                    }
                    it
                }.onEachIndexed { index, value ->
                    _changeSourceProgress.value = index + 1 to value.bookSourceName
                }.collect()
                ensureActive()
                searchFinishCallback?.invoke(searchBooks.isEmpty())
            } catch (e: Exception) {
                ensureActive()
                AppLog.put("换源搜索出错\n${e.localizedMessage}", e)
            }
        }
    }

    private suspend fun search(source: BookSource) {
        val checkAuthor = AppConfig.changeSourceCheckAuthor
        val depth = lookupDepth()
        val resultBooks = WebBook.searchBookAwait(
            source, name,
            filter = { fName, fAuthor ->
                fName == name && (!checkAuthor || fAuthor.contains(author))
            })
        resultBooks.forEach { searchBook ->
            if (depth == 0) publish(searchBook)
            else loadBookInfo(source, searchBook.toBook(), depth)
        }
    }

    private fun lookupDepth(refresh: Boolean = false) = candidateDepth(
        refresh || AppConfig.changeSourceLoadInfo, AppConfig.changeSourceLoadToc,
        AppConfig.changeSourceLoadWordCount
    )

    private suspend fun loadBookInfo(source: BookSource, book: Book, depth: Int) {
        if (book.tocUrl.isEmpty()) WebBook.getBookInfoAwait(source, book)
        if (depth == 1) {
            publish(book.toSearchBook())
            return
        }
        val session = catalog
        val chapters = WebBook.getChapterListAwait(source, book).getOrThrow()
        currentCoroutineContext().ensureActive()
        for (chapter in chapters) {
            chapter.internString()
        }
        book.releaseHtmlData()
        session.remember(book, chapters)
        if (depth == 3 && chapters.isNotEmpty()) {
            loadBookWordCount(source, book, chapters)
        } else {
            val searchBook = book.toSearchBook()
            publish(searchBook)
        }
    }

    private suspend fun loadBookWordCount(
        source: BookSource,
        book: Book,
        chapters: List<BookChapter>
    ) = coroutineScope {
        val original = oldBook ?: book
        val chapterIndex = if (fromReadBookActivity) {
            BookHelp.getDurChapter(original, chapters)
        } else {
            chapters.lastIndex
        }
        val bookChapter = chapters[chapterIndex]
        var title = bookChapter.title.trim()
        if (title.length > 20) {
            title = title.substring(0, 20) + "…"
        }
        val startTime = System.currentTimeMillis()
        val pair = try {
            val nextChapterUrl = chapters.getOrNull(chapterIndex + 1)?.url
            var content = WebBook.getContentAwait(source, book, bookChapter, nextChapterUrl, false)
            content = (contentProcessor ?: ContentProcessor.get(original)).getContent(original, bookChapter, content, false).toString()
            val len = content.length
            len to "[${chapterIndex + 1}] ${title}\n字数：${len}"
        } catch (t: Throwable) {
            if (t is CancellationException) throw t
            -1 to "[${chapterIndex + 1}] ${title}\n获取字数失败：${t.localizedMessage}"
        }
        val endTime = System.currentTimeMillis()
        val searchBook = book.toSearchBook().apply {
            chapterWordCountText = pair.second
            chapterWordCount = pair.first
            respondTime = (endTime - startTime).toInt()
        }
        publish(searchBook)
    }

    fun onLoadWordCountChecked(isChecked: Boolean) {
        if (isChecked) {
            startRefreshList(true)
        }
    }

    /**
     * 刷新列表
     */
    fun startRefreshList(onlyRefreshNoWordCountBook: Boolean = false) {
        lookup.start {
            val rows = synchronized(searchBooks) {
                val subset = searchBooks.filter { !onlyRefreshNoWordCountBook || it.chapterWordCountText == null }
                searchBooks.removeIf { !onlyRefreshNoWordCountBook || it.chapterWordCountText == null }
                subset
            }
            changed()
            rows.asFlow().mapParallelSafe(threadCount) {
                val source = appDb.bookSourceDao.getBookSource(it.origin) ?: return@mapParallelSafe
                withTimeout(60000L) {
                    loadBookInfo(source, it.toBook(), lookupDepth(refresh = true))
                }
            }.catch {
                AppLog.put("换源刷新列表出错\n${it.localizedMessage}", it)
            }.collect()
        }
    }

    private fun getDbSearchBooks(key: String): List<SearchBook> {
        val authorFilter = if (AppConfig.changeSourceCheckAuthor) author else ""
        return if (key.isEmpty()) {
            appDb.searchBookDao.changeSourceByGroup(name, authorFilter, AppConfig.searchGroup)
        } else {
            appDb.searchBookDao.changeSourceSearch(name, authorFilter, key, AppConfig.searchGroup)
        }
    }

    /**
     * 筛选
     */
    fun screen(key: String?) {
        screenKey = key?.trim().orEmpty()
        execute { refresh() }
    }

    fun startOrStopSearch() {
        if (lookup.active) stopSearch() else startSearch()
    }

    fun stopSearch() = lookup.stop()

    fun getToc(
        book: Book,
        onSuccess: (toc: List<BookChapter>, source: BookSource) -> Unit,
        onError: (e: Throwable) -> Unit
    ): Coroutine<Pair<List<BookChapter>, BookSource>> {
        return execute {
            val session = catalog
            val toc = session.toc(book)
            if (toc != null) {
                val source = appDb.bookSourceDao.getBookSource(book.origin)
                return@execute Pair(toc, source ?: throw NoStackTraceException("书源不存在"))
            }
            val result = getToc(book).getOrThrow()
            ensureActive()
            session.remember(book, result.first)
            return@execute result
        }.onSuccess {
            onSuccess.invoke(it.first, it.second)
        }.onError {
            onError.invoke(it)
        }
    }

    suspend fun getToc(book: Book): Result<Pair<List<BookChapter>, BookSource>> {
        return kotlin.runCatching {
            val source = appDb.bookSourceDao.getBookSource(book.origin)
                ?: throw NoStackTraceException("书源不存在")
            if (book.tocUrl.isEmpty()) {
                WebBook.getBookInfoAwait(source, book)
            }
            val toc = WebBook.getChapterListAwait(source, book).getOrThrow()
            Pair(toc, source)
        }
    }

    fun disableSource(searchBook: SearchBook) {
        execute {
            appDb.bookSourceDao.getBookSource(searchBook.origin)?.let { source ->
                source.enabled = false
                appDb.bookSourceDao.update(source)
            }
            searchBooks.remove(searchBook)
            changed()
        }
    }

    fun topSource(searchBook: SearchBook) {
        execute {
            appDb.bookSourceDao.getBookSource(searchBook.origin)?.let { source ->
                val minOrder = appDb.bookSourceDao.minOrder - 1
                source.customOrder = minOrder
                searchBook.originOrder = source.customOrder
                appDb.bookSourceDao.update(source)
                updateSource(searchBook)
            }
            changed()
        }
    }

    fun bottomSource(searchBook: SearchBook) {
        execute {
            appDb.bookSourceDao.getBookSource(searchBook.origin)?.let { source ->
                val maxOrder = appDb.bookSourceDao.maxOrder + 1
                source.customOrder = maxOrder
                searchBook.originOrder = source.customOrder
                appDb.bookSourceDao.update(source)
                updateSource(searchBook)
            }
            changed()
        }
    }

    fun updateSource(searchBook: SearchBook) {
        appDb.searchBookDao.update(searchBook)
    }

    fun del(searchBook: SearchBook) {
        execute {
            SourceHelp.deleteBookSource(searchBook.origin)
            appDb.searchBookDao.delete(searchBook)
        }
        searchBooks.remove(searchBook)
        changed()
    }

    fun autoChangeSource(
        bookType: Int?,
        onSuccess: (book: Book, toc: List<BookChapter>, source: BookSource) -> Unit
    ) {
        execute {
            synchronized(searchBooks) { searchBooks.toList() }.forEach {
                ensureActive()
                if (it.type == bookType) {
                    val book = it.toBook()
                    val result = getToc(book).getOrNull()
                    if (result != null) {
                        return@execute Triple(book, result.first, result.second)
                    }
                }
            }
            throw NoStackTraceException("没有有效源")
        }.onSuccess {
            onSuccess.invoke(it.first, it.second, it.third)
        }.onError {
            context.toastOnUi("自动换源失败\n${it.localizedMessage}")
        }
    }

    fun setBookScore(searchBook: SearchBook, score: Int) {
        execute {
            SourceConfig.setBookScore(searchBook.origin, searchBook.name, searchBook.author, score)
            changed()
        }
    }

    fun getBookScore(searchBook: SearchBook): Int {
        return SourceConfig.getBookScore(searchBook.origin, searchBook.name, searchBook.author)
    }
}
