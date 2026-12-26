package com.farfarfun.funread.ui.book.info

import com.farfarfun.funread.base.confirmBookRemoval
import com.farfarfun.funread.api.ReaderTarget
import com.farfarfun.funread.api.readerTarget
import com.farfarfun.funread.utils.readerIntent
import android.os.Bundle
import android.view.Menu
import android.view.MenuItem
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.R
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.constant.AppPattern.FileKind
import com.farfarfun.funread.constant.Theme
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.data.entities.BookChapter
import com.farfarfun.funread.data.entities.BookSource
import com.farfarfun.funread.help.book.getRemoteUrl
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.book.isLocalTxt
import com.farfarfun.funread.help.book.isWebFile
import com.farfarfun.funread.api.saveTocPosition
import com.farfarfun.funread.api.saveShelfCover
import com.farfarfun.funread.api.ShelfGroupSelection
import com.farfarfun.funread.api.saveShelfVariable
import com.farfarfun.funread.api.setShelfUpdateEnabled
import com.farfarfun.funread.help.config.LocalConfig
import com.farfarfun.funread.base.readerConfirmation
import com.farfarfun.funread.base.chooseOption
import com.farfarfun.funread.ui.about.AppLogDialog
import com.farfarfun.funread.ui.book.changecover.ChangeCoverDialog
import com.farfarfun.funread.ui.book.changesource.ChangeBookSourceDialog
import com.farfarfun.funread.ui.book.group.GroupSelectDialog
import com.farfarfun.funread.ui.book.info.edit.BookInfoEditActivity
import com.farfarfun.funread.ui.book.read.ReadBookActivity.Companion.RESULT_DELETED
import com.farfarfun.funread.ui.book.search.SearchActivity
import com.farfarfun.funread.ui.book.source.edit.BookSourceEditActivity
import com.farfarfun.funread.ui.book.toc.TocActivityResult
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.ui.login.SourceLoginActivity
import com.farfarfun.funread.ui.widget.dialog.PhotoDialog
import com.farfarfun.funread.api.saveSourceVariable
import com.farfarfun.funread.ui.widget.dialog.VariableDialog
import com.farfarfun.funread.ui.widget.dialog.WaitDialog
import com.farfarfun.funread.utils.GSON
import com.farfarfun.funread.utils.StartActivityContract
import com.farfarfun.funread.utils.longToastOnUi
import com.farfarfun.funread.utils.openFileUri
import com.farfarfun.funread.utils.sendToClip
import com.farfarfun.funread.utils.shareWithQr
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.startActivity
import com.farfarfun.funread.utils.toastOnUi
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

abstract class BookInfoHost<VB : androidx.viewbinding.ViewBinding> :
    VMBaseActivity<VB, BookInfoViewModel>(toolBarTheme = Theme.Dark),
    GroupSelectDialog.CallBack,
    ChangeBookSourceDialog.CallBack,
    ChangeCoverDialog.CallBack,
    VariableDialog.Callback {

    private val tocActivityResult = registerForActivityResult(TocActivityResult()) {
        it?.let {
            viewModel.getBook(false)?.let { book ->
                lifecycleScope.launch {
                    withContext(IO) { book.saveTocPosition(it.first, it.second) }
                    chapterChanged = it.third
                    startReadActivity(book)
                }
            }
        } ?: let {
            if (!viewModel.inBookshelf) {
                viewModel.delBook()
            }
        }
    }
    private val localBookTreeSelect = registerForActivityResult(HandleFileContract()) {
        viewModel.resumeDownload(it.uri)
    }
    private val readBookResult = registerForActivityResult(
        ActivityResultContracts.StartActivityForResult()
    ) {
        viewModel.upBook(intent)
        when (it.resultCode) {
            RESULT_OK -> {
                viewModel.inBookshelf = true
                upTvBookshelf()
            }

            RESULT_DELETED -> {
                setResult(RESULT_OK)
                finish()
            }
        }
    }
    private val infoEditResult = registerForActivityResult(
        StartActivityContract(BookInfoEditActivity::class.java)
    ) {
        if (it.resultCode == RESULT_OK) {
            viewModel.upEditBook()
        }
    }
    private val editSourceResult = registerForActivityResult(
        StartActivityContract(BookSourceEditActivity::class.java)
    ) {
        if (it.resultCode == RESULT_CANCELED) {
            return@registerForActivityResult
        }
        book?.let { book ->
            viewModel.resolveSource(book) {
                viewModel.bookSource = it
                viewModel.refreshBook(book)
            }
        }
    }
    private var chapterChanged = false
    private val waitDialog by lazy { WaitDialog(this) }
    protected val book get() = viewModel.getBook(false)

    override val viewModel by viewModels<BookInfoViewModel>()

    protected abstract fun showBook(book: Book)
    protected abstract fun showCover(book: Book)
    protected abstract fun upGroup(groupId: Long)
    protected abstract fun upLoading(isLoading: Boolean, chapterList: List<BookChapter>? = null)

    protected abstract fun upTvBookshelf()

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        viewModel.bookData.observe(this) { showBook(it) }
        viewModel.chapterListData.observe(this) { upLoading(false, it) }
        viewModel.waitDialogData.observe(this) { upWaitDialogStatus(it) }
        if (savedInstanceState == null || viewModel.bookData.value == null) viewModel.initData(intent)
    }

    protected fun prepareBookActions(menu: Menu) {
        menu.findItem(R.id.menu_edit)?.isVisible = viewModel.inBookshelf
        menu.findItem(R.id.menu_can_update)?.isChecked =
            viewModel.bookData.value?.canUpdate ?: true
        menu.findItem(R.id.menu_split_long_chapter)?.isChecked =
            viewModel.bookData.value?.getSplitLongChapter() ?: true
        menu.findItem(R.id.menu_login)?.isVisible =
            !viewModel.bookSource?.loginUrl.isNullOrBlank()
        menu.findItem(R.id.menu_set_source_variable)?.isVisible =
            viewModel.bookSource != null
        menu.findItem(R.id.menu_set_book_variable)?.isVisible =
            viewModel.bookSource != null
        menu.findItem(R.id.menu_can_update)?.isVisible =
            viewModel.bookSource != null
        menu.findItem(R.id.menu_split_long_chapter)?.isVisible =
            viewModel.bookData.value?.isLocalTxt ?: false
        menu.findItem(R.id.menu_upload)?.isVisible =
            viewModel.bookData.value?.isLocal ?: false
        menu.findItem(R.id.menu_delete_alert)?.isChecked =
            LocalConfig.bookInfoDeleteAlert
    }

    override fun onCompatOptionsItemSelected(item: MenuItem): Boolean {
        when (item.itemId) {
            R.id.menu_edit -> {
                viewModel.getBook()?.let {
                    infoEditResult.launch {
                        putExtra("bookUrl", it.bookUrl)
                    }
                }
            }

            R.id.menu_share_it -> {
                viewModel.getBook()?.let {
                    val bookJson = GSON.toJson(it)
                    val shareStr = "${it.bookUrl}#$bookJson"
                    shareWithQr(shareStr, it.name)
                }
            }

            R.id.menu_refresh -> {
                refreshBook()
            }

            R.id.menu_login -> viewModel.bookSource?.let {
                startActivity<SourceLoginActivity> {
                    putExtra("type", "bookSource")
                    putExtra("key", it.bookSourceUrl)
                }
            }

            R.id.menu_top -> viewModel.topBook()
            R.id.menu_set_source_variable -> setSourceVariable()
            R.id.menu_set_book_variable -> setBookVariable()
            R.id.menu_copy_book_url -> viewModel.getBook()?.bookUrl?.let {
                sendToClip(it)
            }

            R.id.menu_copy_toc_url -> viewModel.getBook()?.tocUrl?.let {
                sendToClip(it)
            }

            R.id.menu_can_update -> {
                viewModel.getBook()?.let {
                    val enabled = !it.canUpdate
                    it.canUpdate = enabled
                    if (viewModel.inBookshelf) viewModel.editDetails { it.setShelfUpdateEnabled(enabled) }
                }
            }

            R.id.menu_clear_cache -> viewModel.clearCache()
            R.id.menu_log -> showDialogFragment<AppLogDialog>()
            R.id.menu_split_long_chapter -> {
                upLoading(true)
                viewModel.getBook()?.let {
                    viewModel.splitLongChapter(it, !item.isChecked)
                }
                item.isChecked = !item.isChecked
                if (!item.isChecked) longToastOnUi(R.string.need_more_time_load_content)
            }

            R.id.menu_delete_alert -> LocalConfig.bookInfoDeleteAlert = !item.isChecked
            R.id.menu_upload -> {
                viewModel.getBook()?.let { book ->
                    book.getRemoteUrl()?.let {
                        readerConfirmation(R.string.draw, getString(R.string.sure_upload),
                            negative = android.R.string.cancel) { confirmed ->
                            if (confirmed == true && this.book === book) viewModel.uploadBook(book)
                        }
                    } ?: viewModel.uploadBook(book)
                }
            }
        }
        return super.onCompatOptionsItemSelected(item)
    }

    override fun observeLiveBus() {
        viewModel.downloadResult.observe(this) { result ->
            if (result == null || !viewModel.consumeDownload(result)) return@observe
            val entries = result.entries
            when {
                result.book != null -> if (result.request.read) readBook(result.book)
                result.file == null -> localBookTreeSelect.launch { title = getString(R.string.select_book_folder) }
                entries == null -> openFileUri(result.file.uri, "*/*")
                entries.isEmpty() -> toastOnUi(R.string.unsupport_archivefile_entry)
                entries.size == 1 -> viewModel.importArchiveBook(result, entries.single())
                else -> chooseOption(R.string.import_select_book, entries) { index ->
                    viewModel.importArchiveBook(result, entries[index])
                }
            }
        }
    }

    private fun refreshBook() {
        upLoading(true)
        viewModel.getBook()?.let {
            viewModel.refreshBook(it)
        }
    }

    protected fun detailAction(action: String) {
        when (action) {
            "cover" -> {
                viewModel.getBook()?.let {
                    showDialogFragment(
                        ChangeCoverDialog(it.name, it.author)
                    )
                }
            }
            "photo" -> {
                viewModel.getBook()?.getDisplayCover()?.let { path ->
                    showDialogFragment(PhotoDialog(path))
                }
            }
            "read" -> {
                viewModel.getBook()?.let { book ->
                    if (book.isWebFile) {
                        showWebFileDownloadAlert(read = true)
                    } else {
                        readBook(book)
                    }
                }
            }
            "shelf" -> {
                viewModel.getBook()?.let { book ->
                    if (viewModel.inBookshelf) {
                        deleteBook()
                    } else {
                        if (book.isWebFile) {
                            showWebFileDownloadAlert()
                        } else {
                            viewModel.addToBookshelf {
                                upTvBookshelf()
                            }
                        }
                    }
                }
            }
            "origin" -> {
                viewModel.getBook()?.let { book ->
                    if (book.isLocal) return@let
                    viewModel.resolveSource(book) { source ->
                        if (source == null) toastOnUi(R.string.error_no_source)
                        else editSourceResult.launch { putExtra("sourceUrl", source.bookSourceUrl) }
                    }
                }
            }
            "source" -> {
                viewModel.getBook()?.let { book ->
                    showDialogFragment(ChangeBookSourceDialog(book.name, book.author))
                }
            }
            "toc" -> {
                if (viewModel.chapterListData.value.isNullOrEmpty()) {
                    toastOnUi(R.string.chapter_list_empty)
                    return
                }
                viewModel.getBook()?.let { book ->
                    if (!viewModel.inBookshelf) {
                        viewModel.prepareReading(book) { openChapterList() }
                    } else {
                        openChapterList()
                    }
                }
            }
            "group" -> {
                viewModel.getBook()?.let {
                    showDialogFragment(
                        GroupSelectDialog(it.group)
                    )
                }
            }
            "author" -> {
                viewModel.getBook(false)?.let { book ->
                    startActivity<SearchActivity> {
                        putExtra("key", book.author)
                    }
                }
            }
            "name" -> {
                viewModel.getBook(false)?.let { book ->
                    startActivity<SearchActivity> {
                        putExtra("key", book.name)
                    }
                }
            }
            "refresh" -> refreshBook()
            else -> error("Unknown book detail action")
        }
    }

    private fun setSourceVariable() {
        lifecycleScope.launch {
            val source = viewModel.bookSource
            if (source == null) {
                toastOnUi("书源不存在")
                return@launch
            }
            val comment =
                source.getDisplayVariableComment("源变量可在js中通过source.getVariable()获取")
            val variable = withContext(IO) { source.getVariable() }
            showDialogFragment(
                VariableDialog(
                    getString(R.string.set_source_variable),
                    "source:${source.getKey()}",
                    variable,
                    comment
                )
            )
        }
    }

    private fun setBookVariable() {
        lifecycleScope.launch {
            val source = viewModel.bookSource
            if (source == null) {
                toastOnUi("书源不存在")
                return@launch
            }
            val book = viewModel.getBook() ?: return@launch
            val variable = withContext(IO) { book.getCustomVariable() }
            val comment = source.getDisplayVariableComment(
                """书籍变量可在js中通过book.getVariable("custom")获取"""
            )
            showDialogFragment(
                VariableDialog(
                    getString(R.string.set_book_variable),
                    "book:${book.bookUrl}",
                    variable,
                    comment
                )
            )
        }
    }

    override fun setVariable(key: String, variable: String?) {
        val source = viewModel.bookSource
        val book = viewModel.bookData.value
        when {
            source != null && key == "source:${source.getKey()}" -> source.saveSourceVariable(source.getKey(), variable)
            book != null && key == "book:${book.bookUrl}" -> {
                if (viewModel.inBookshelf) book.saveShelfVariable(variable)
                else book.putCustomVariable(variable)
            }
            else -> error("书籍或书源已改变，请重新打开变量编辑器")
        }
    }

    private fun deleteBook() {
        val target = viewModel.getBook()?.copy() ?: return
        fun remove(deleteFile: Boolean) {
            if (viewModel.getBook(false)?.bookUrl != target.bookUrl) return
            viewModel.delBook(deleteFile, target) {
                setResult(RESULT_OK)
                finish()
            }
        }
        if (LocalConfig.bookInfoDeleteAlert) {
            confirmBookRemoval(target.isLocal, positive = R.string.yes, remove = ::remove)
        } else {
            remove(LocalConfig.deleteBookOriginal)
        }
    }

    private fun openChapterList() {
        viewModel.getBook()?.let {
            tocActivityResult.launch(it.bookUrl)
        }
    }

    private fun showWebFileDownloadAlert(read: Boolean = false) {
        val webFiles = viewModel.webFiles
        if (webFiles.isEmpty()) {
            toastOnUi("没有可供下载的文件")
            return
        }
        chooseOption(R.string.download_and_import_file, webFiles.map { it.name }) { index ->
            val webFile = webFiles[index]
            if (webFile !in viewModel.webFiles) return@chooseOption
            if (webFile.kind == FileKind.BOOK || webFile.kind == FileKind.ARCHIVE) {
                viewModel.downloadFile(webFile, read)
            } else {
                readerConfirmation(R.string.draw, getString(R.string.file_not_supported, webFile.name),
                    positive = R.string.open_fun) { confirmed ->
                    if (confirmed == true) viewModel.downloadFile(webFile, read = false)
                }
            }
        }
    }

    private fun readBook(book: Book) {
        viewModel.prepareReading(book) { startReadActivity(book) }
    }

    private fun startReadActivity(book: Book) {
        val target = book.readerTarget()
        val intent = readerIntent(target, newTask = false)
            .putExtra("inBookshelf", viewModel.inBookshelf)
        if (target.mode != ReaderTarget.Mode.AUDIO) intent.putExtra("chapterChanged", chapterChanged)
        readBookResult.launch(intent)
    }

    override val oldBook: Book?
        get() = viewModel.bookData.value

    override fun changeTo(source: BookSource, book: Book, toc: List<BookChapter>) {
        viewModel.changeTo(source, book, toc)
    }

    override fun coverChangeTo(coverUrl: String) {
        viewModel.bookData.value?.let { book ->
            book.customCoverUrl = coverUrl
            showCover(book)
            if (viewModel.inBookshelf) viewModel.editDetails { book.saveShelfCover(coverUrl) }
        }
    }

    override fun upGroup(requestCode: Int, selection: ShelfGroupSelection) {
        val adding = !viewModel.inBookshelf && selection.mask != 0L
        viewModel.assignGroups(selection) {
            upGroup(selection.mask)
            if (adding) upTvBookshelf()
        }
    }

    private fun upWaitDialogStatus(isShow: Boolean) {
        val showText = if (viewModel.uploading) "上传中....." else "Loading....."
        if (isShow) {
            waitDialog.run {
                setText(showText)
                show()
            }
        } else {
            waitDialog.dismiss()
        }
    }

}
