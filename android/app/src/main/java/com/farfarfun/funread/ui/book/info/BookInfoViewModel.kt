package com.farfarfun.funread.ui.book.info

import com.farfarfun.funread.api.DetailWrite
import com.farfarfun.funread.api.ShelfGroupSelection
import com.farfarfun.funread.api.saveShelfGroup
import com.farfarfun.funread.api.acceptDetails
import com.farfarfun.funread.api.persistDetails
import com.farfarfun.funread.api.findDetails
import com.farfarfun.funread.api.shelfDetails
import com.farfarfun.funread.api.editedBook
import com.farfarfun.funread.api.editedBookSource
import com.farfarfun.funread.api.detailChapters
import com.farfarfun.funread.api.detailGroups
import com.farfarfun.funread.api.rebuildDirectory
import com.farfarfun.funread.api.refreshLocalDetails
import com.farfarfun.funread.api.reloadLocalDirectory
import com.farfarfun.funread.api.switchSourceTo
import com.farfarfun.funread.api.WebFile
import com.farfarfun.funread.api.SourceRequests
import com.farfarfun.funread.api.downloadOptions
import com.farfarfun.funread.api.sameSearchSource
import com.farfarfun.funread.api.sameSourceBook
import com.farfarfun.funread.api.saveDownload
import com.farfarfun.funread.api.acceptUpload
import com.farfarfun.funread.api.uploadLocalBook
import com.farfarfun.funread.help.AppWebDav
import com.farfarfun.funread.api.archiveBooks
import com.farfarfun.funread.api.importArchiveEntry
import kotlinx.coroutines.launch
import android.app.Application
import android.content.Intent
import android.net.Uri
import androidx.lifecycle.MutableLiveData
import androidx.lifecycle.viewModelScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.BaseViewModel
import com.farfarfun.funread.constant.AppLog
import com.farfarfun.funread.constant.AppPattern.FileKind
import com.farfarfun.funread.constant.EventBus
import com.farfarfun.funread.api.replaceDetailChapters
import com.farfarfun.funread.api.saveShelfCover
import com.farfarfun.funread.api.moveToShelfTop
import com.farfarfun.funread.api.removeShelfBooks
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.exception.NoBooksDirException
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.book.isNotShelf
import com.farfarfun.funread.help.book.isWebFile
import com.farfarfun.funread.help.book.updateTo
import com.farfarfun.funread.help.coroutine.Coroutine
import com.farfarfun.funread.model.BookCover
import com.farfarfun.funread.model.ReadBook
import com.farfarfun.funread.model.ReadManga
import com.farfarfun.funread.model.webBook.WebBook
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.postEvent
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers.IO

class BookInfoViewModel(application: Application) : BaseViewModel(application) {
    val bookData = MutableLiveData<Book>()
    val chapterListData = MutableLiveData<List<BookChapter>>()
    private val downloads = SourceRequests()
    @Volatile
    internal var webFiles = emptyList<WebFile>()
        private set
    var inBookshelf = false
    @Volatile
    var bookSource: BookSource? = null
    private var changeSourceCoroutine: Coroutine<*>? = null
    val waitDialogData = MutableLiveData<Boolean>()
    internal class Download(val target: Book, val source: BookSource, val option: WebFile, val read: Boolean) {
        val original = target.copy()
    }
    internal class DownloadResult(
        val request: Download, val book: Book? = null, val file: FileDoc? = null, val entries: List<String>? = null
    )
    internal val downloadResult = MutableLiveData<DownloadResult?>()
    private var waitingForFolder: Download? = null

    fun initData(intent: Intent) {
        executeLazy {
            findDetails(intent.getStringExtra("name").orEmpty(), intent.getStringExtra("author").orEmpty(),
                intent.getStringExtra("bookUrl").orEmpty())
        }.onSuccess {
            inBookshelf = it.shelved
            upBook(it.book)
        }.onError {
            AppLog.put(it.localizedMessage, it)
            context.toastOnUi(it.localizedMessage)
        }.start()
    }

    fun resolveSource(book: Book, success: (BookSource?) -> Unit) {
        val origin = book.origin
        executeLazy { editedBookSource(origin) }.onSuccess {
            if (bookData.value === book && book.origin == origin) success(it)
        }.onError { context.toastOnUi(it.localizedMessage) }.start()
    }

    fun upBook(intent: Intent) {
        execute {
            val name = intent.getStringExtra("name") ?: ""
            val author = intent.getStringExtra("author") ?: ""
            shelfDetails(name, author)?.let { book ->
                upBook(book)
            }
        }
    }

    private fun upBook(book: Book) {
        execute {
            bookData.postValue(book)
            upCoverByRule(book)
            bookSource = if (book.isLocal) null else
                editedBookSource(book.origin)
            if (book.tocUrl.isEmpty() && !book.isLocal) {
                loadBookInfo(book, runPreUpdateJs = inBookshelf)
            } else {
                val chapterList = detailChapters(book.bookUrl)
                if (chapterList.isNotEmpty()) {
                    chapterListData.postValue(chapterList)
                } else {
                    loadChapter(book)
                }
            }
        }
    }

    private fun upCoverByRule(book: Book) {
        execute {
            if (book.coverUrl.isNullOrBlank() && book.customCoverUrl.isNullOrBlank()) {
                val coverUrl = BookCover.searchCover(book)
                if (coverUrl.isNullOrBlank()) {
                    return@execute
                }
                if (bookData.value !== book || !book.customCoverUrl.isNullOrBlank()) return@execute
                if (inBookshelf) book.saveShelfCover(coverUrl) else book.customCoverUrl = coverUrl
                bookData.postValue(book)
            }
        }
    }

    fun refreshBook(book: Book) {
        if (book.isLocal) {
            loadLocal(book, update = ::refreshLocalDetails)
        } else {
            bookSource?.let { book.originName = it.bookSourceName }
            loadBookInfo(book, false)
        }
    }

    internal fun splitLongChapter(book: Book, enabled: Boolean) {
        loadLocal(book) { rebuildDirectory(it, null, enabled) }
    }

    private fun loadLocal(
        book: Book, scope: CoroutineScope = viewModelScope, update: suspend (Book) -> Book
    ) {
        val original = book.copy(readConfig = book.readConfig?.copy())
        executeLazy(scope) {
            val saved = update(original)
            ReadBook.onChapterListUpdated(saved, previous = original)
            saved to detailChapters(saved.bookUrl)
        }.onSuccess { (saved, rows) ->
            if (bookData.value !== book) return@onSuccess
            bookData.value = saved
            chapterListData.value = rows
        }.onError {
            if (bookData.value !== book) return@onError
            chapterListData.value = chapterListData.value.orEmpty()
            context.toastOnUi("LoadTocError:${it.localizedMessage}")
        }.start()
    }

    fun loadBookInfo(
        book: Book,
        canReName: Boolean = true,
        runPreUpdateJs: Boolean = true,
        scope: CoroutineScope = viewModelScope
    ) {
        if (book.isLocal) {
            loadLocal(book, scope) { reloadLocalDirectory(it, it) }
        } else {
            val bookSource = bookSource ?: let {
                chapterListData.postValue(emptyList())
                context.toastOnUi(R.string.error_no_source)
                return
            }
            WebBook.getBookInfo(scope, bookSource, book, canReName = canReName)
                .onSuccess(IO) {
                    val dbBook = shelfDetails(book.name, book.author)
                    if (!inBookshelf && dbBook != null && !dbBook.isNotShelf && dbBook.origin == book.origin) {
                        /**
                         * book 来自搜索时(inBookshelf == false)，搜索的书名不存在于书架，但是加载详情后，书名更新，存在同名书籍
                         * 此时 book 的数据会与数据库中的不同，需要更新 #3652 #4619
                         * book 加载详情后虽然书名作者相同，但是又可能不是数据库中(书源不同)的那本书 #3149
                         */
                        dbBook.updateTo(it)
                        inBookshelf = true
                    }
                    bookData.postValue(it)
                    if (inBookshelf) {
                        it.save()
                    }
                    if (it.isWebFile) {
                        loadWebFile(it)
                    } else {
                        loadChapter(it, runPreUpdateJs)
                    }
                }.onError {
                    AppLog.put("获取书籍信息失败\n${it.localizedMessage}", it)
                    context.toastOnUi(R.string.error_get_book_info)
                }
        }
    }

    private fun loadChapter(
        book: Book,
        runPreUpdateJs: Boolean = true,
        scope: CoroutineScope = viewModelScope
    ) {
        if (book.isLocal) {
            loadLocal(book, scope) { reloadLocalDirectory(it, it) }
        } else {
            val bookSource = bookSource ?: let {
                chapterListData.postValue(emptyList())
                context.toastOnUi(R.string.error_no_source)
                return
            }
            val oldBook = book.copy(readConfig = book.readConfig?.copy())
            WebBook.getChapterList(scope, bookSource, book, runPreUpdateJs)
                .onSuccess(IO) {
                    if (inBookshelf) {
                        replaceDetailChapters(oldBook, book, it)
                        ReadBook.onChapterListUpdated(book, previous = oldBook)
                    }
                    bookData.postValue(book)
                    chapterListData.postValue(it)
                }.onError {
                    chapterListData.postValue(emptyList())
                    AppLog.put("获取目录失败\n${it.localizedMessage}", it)
                    context.toastOnUi(R.string.error_get_chapter_list)
                }
        }
    }


    fun loadGroup(groupId: Long, success: ((groupNames: String?) -> Unit)) {
        execute {
            detailGroups(groupId)
        }.onSuccess {
            success.invoke(it)
        }
    }

    private fun loadWebFile(book: Book) {
        val source = bookSource ?: return
        viewModelScope.launch {
            if (bookData.value !== book || source !== bookSource) return@launch
            webFiles = emptyList()
            downloads.start(viewModelScope, { book.downloadOptions(source) }) { result ->
                if (bookData.value !== book || source !== bookSource) return@start
                result.onSuccess { webFiles = it }.onFailure {
                    context.toastOnUi("LoadWebFileError\n${it.localizedMessage}")
                }
            }
        }
    }

    internal var uploading = false
        private set

    internal fun uploadBook(book: Book) {
        if (bookData.value !== book || !book.isLocal || waitDialogData.value == true) return
        val previous = book.copy(readConfig = book.readConfig?.copy())
        uploading = true
        waitDialogData.value = true
        executeLazy {
            val dav = checkNotNull(AppWebDav.defaultBookWebDav) { "未配置 WebDAV" }
            dav.uploadLocalBook(previous) {
                check(bookData.value === book && book.sameSourceBook(previous) &&
                    AppWebDav.defaultBookWebDav === dav) { "书籍或服务器已变更" }
            }
        }.onSuccess { saved ->
            for (active in listOf(book, ReadBook.book, ReadManga.book)) {
                if (active != null && active.sameSourceBook(previous)) active.acceptUpload(saved)
            }
            if (bookData.value === book) bookData.value = book
        }.onError {
            if (bookData.value === book) context.toastOnUi(it.localizedMessage)
        }.onFinally {
            uploading = false
            waitDialogData.value = false
        }.start()
    }

    private fun current(request: Download) =
        bookData.value === request.target && bookSource === request.source && request.option in webFiles &&
            request.target.sameSourceBook(request.original) && request.option.bookUrl == request.original.bookUrl &&
            request.source.bookSourceUrl == request.original.origin

    internal fun downloadFile(file: WebFile, read: Boolean) {
        val request = Download(bookData.value ?: return, bookSource ?: return, file, read)
        if (waitingForFolder != null && waitingForFolder?.let(::current) == true) return
        waitingForFolder = null
        runDownload(request)
    }

    internal fun resumeDownload(folder: Uri?) {
        val request = waitingForFolder ?: return
        waitingForFolder = null
        if (folder == null || !current(request)) return
        AppConfig.defaultBookTreeUri = folder.toString()
        runDownload(request, retried = true)
    }

    internal fun importArchiveBook(result: DownloadResult, entry: String) {
        if (entry !in result.entries.orEmpty() || result.file == null) return
        runDownload(result.request, archive = result.file, entry = entry)
    }

    private fun runDownload(request: Download, retried: Boolean = false, archive: FileDoc? = null, entry: String? = null) {
        if (waitDialogData.value == true || !current(request)) return
        waitDialogData.value = true
        executeLazy {
            if (archive != null && entry != null) {
                val local = importArchiveEntry(archive, entry, request.original, coroutineContext) {
                    check(current(request) && editedBookSource(request.original.origin)?.sameSearchSource(request.source) == true) {
                        "书籍或书源已变更，请重新打开"
                    }
                }
                DownloadResult(request, book = local)
            } else {
                val (uri, local) = request.target.saveDownload(request.option, request.source) {
                    check(current(request)) { "书籍已变更" }
                }
                if (local != null) DownloadResult(request, book = local)
                else {
                    val file = FileDoc.fromUri(uri, false)
                    val entries = if (request.option.kind == FileKind.ARCHIVE)
                        archiveBooks(file) else null
                    DownloadResult(request, file = file, entries = entries)
                }
            }
        }.onSuccess { result ->
            waitDialogData.value = false
            if (!current(request)) return@onSuccess
            result.book?.let { changeToLocalBook(it) }
            downloadResult.value = result
        }.onError {
            waitDialogData.value = false
            if (!current(request)) return@onError
            if (!retried && archive == null && (it is NoBooksDirException || it is SecurityException)) {
                waitingForFolder = request
                downloadResult.value = DownloadResult(request)
            } else {
                AppLog.put("ImportWebFileError\n${it.localizedMessage}", it)
                context.toastOnUi("ImportWebFileError\n${it.localizedMessage}")
            }
        }.start()
    }

    internal fun consumeDownload(result: DownloadResult): Boolean {
        if (downloadResult.value !== result) return false
        downloadResult.value = null
        return if (result.book == null) current(result.request)
            else bookData.value?.sameSourceBook(result.book) == true
    }

    fun changeTo(source: BookSource, book: Book, toc: List<BookChapter>) {
        changeSourceCoroutine?.cancel()
        changeSourceCoroutine = execute {
            if (inBookshelf) bookData.value.switchSourceTo(book, toc)
            else bookData.value?.migrateTo(book, toc)
            bookSource = source
            bookData.postValue(book)
            chapterListData.postValue(toc)
        }.onError {
            AppLog.put("换源失败\n$it", it, true)
        }.onSuccess {
            postEvent(EventBus.SOURCE_CHANGED, book.bookUrl)
        }
    }

    private val detailWrites = IO.limitedParallelism(1)

    internal fun editDetails(write: () -> Unit) {
        execute(context = detailWrites) { write() }.onError { context.toastOnUi(it.localizedMessage) }
    }

    fun topBook() {
        val current = bookData.value ?: return
        editDetails { current.moveToShelfTop() }
    }

    fun saveBook(book: Book) = writeDetails(book, DetailWrite.Save)

    fun prepareReading(book: Book, success: () -> Unit) =
        writeDetails(book, if (inBookshelf) DetailWrite.Save else DetailWrite.Preview, success)

    fun addToBookshelf(success: () -> Unit) {
        val book = bookData.value ?: return
        writeDetails(book, DetailWrite.Add, success)
    }

    internal fun assignGroups(selection: ShelfGroupSelection, success: () -> Unit) {
        val book = getBook() ?: return
        if (inBookshelf) {
            executeLazy(context = detailWrites) { book.saveShelfGroup(selection) }.onSuccess {
                if (bookData.value === book) success()
            }.onError { context.toastOnUi(it.localizedMessage) }.start()
        } else if (selection.mask != 0L) {
            writeDetails(book, DetailWrite.Add, success, selection)
        } else {
            book.group = 0L
            success()
        }
    }

    private fun writeDetails(
        book: Book, action: DetailWrite, success: (() -> Unit)? = null, selection: ShelfGroupSelection? = null
    ) {
        val chapters = if (action == DetailWrite.Save) null else chapterListData.value?.toList()
        val snapshot = book.copy()
        executeLazy(context = detailWrites) {
            persistDetails(snapshot, chapters, action, selection)
        }.onSuccess {
            if (bookData.value !== book || book.bookUrl != it.bookUrl) return@onSuccess
            book.acceptDetails(it)
            if (selection != null) book.group = it.group
            if (action == DetailWrite.Add) inBookshelf = true
            success?.invoke()
        }.onError { context.toastOnUi(it.localizedMessage) }.start()
    }

    fun getBook(toastNull: Boolean = true): Book? {
        val book = bookData.value
        if (toastNull && book == null) {
            context.toastOnUi("book is null")
        }
        return book
    }

    fun delBook(deleteOriginal: Boolean = false, target: Book? = bookData.value, success: (() -> Unit)? = null) {
        execute {
            target?.let {
                removeShelfBooks(listOf(it), deleteOriginal)
                inBookshelf = false
            }
        }.onSuccess {
            success?.invoke()
        }
    }

    fun clearCache() {
        execute {
            BookHelp.clearCache(bookData.value!!)
            if (ReadBook.book?.bookUrl == bookData.value!!.bookUrl) {
                ReadBook.clearTextChapter()
            }
            if (ReadManga.book?.bookUrl == bookData.value!!.bookUrl) {
                ReadManga.clearMangaChapter()
            }
        }.onSuccess {
            context.toastOnUi(R.string.clear_cache_success)
        }.onError {
            context.toastOnUi("清理缓存出错\n${it.localizedMessage}")
        }
    }

    fun upEditBook() {
        val current = bookData.value ?: return
        executeLazy { editedBook(current.bookUrl) }.onSuccess {
            if (bookData.value === current && it != null) bookData.value = it
        }.onError { context.toastOnUi(it.localizedMessage) }.start()
    }

    private fun changeToLocalBook(localBook: Book) {
        inBookshelf = true
        bookSource = null
        webFiles = emptyList()
        bookData.value = localBook
        loadChapter(localBook)
    }
}
