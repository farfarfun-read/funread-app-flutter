package com.farfarfun.funread.ui.book.import

import androidx.lifecycle.ViewModel
import com.farfarfun.funread.R
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.api.archiveBooks
import com.farfarfun.funread.api.shelfFile
import com.farfarfun.funread.api.shelfArchiveEntry
import com.farfarfun.funread.api.downloadedArchive
import com.farfarfun.funread.utils.ArchiveUtils
import com.farfarfun.funread.api.importArchiveEntry
import com.farfarfun.funread.base.readerConfirmation
import com.farfarfun.funread.base.chooseOption
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.Dispatchers.IO
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.databinding.ActivityImportBookBinding
import com.farfarfun.funread.help.config.AppConfig
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.startActivityForBook
import com.farfarfun.funread.utils.toastOnUi
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlin.coroutines.resume

abstract class ImportHost<VM : ViewModel> :
    VMBaseActivity<ActivityImportBookBinding, VM>() {

    final override val binding by viewBinding(ActivityImportBookBinding::inflate)

    private var localBookTreeSelectListener: ((Boolean) -> Unit)? = null
    internal abstract val localFiles: Boolean
    internal abstract val sortItem: Int
    internal abstract fun goBackDir(): Boolean
    internal abstract fun runFileAction(id: Int)
    internal abstract fun onClickSelectBarMainAction()
    internal val searchHint get() = getString(R.string.screen) + " • " +
        getString(if (localFiles) R.string.local_book else R.string.remote_book)

    val localBookTreeSelect = registerForActivityResult(HandleFileContract()) {
        it.uri?.let { treeUri ->
            AppConfig.defaultBookTreeUri = treeUri.toString()
            localBookTreeSelectListener?.invoke(true)
        } ?: localBookTreeSelectListener?.invoke(false)
    }

    /**
     * 设置书籍保存位置
     */
    protected suspend fun setBookStorage() = suspendCancellableCoroutine sc@{ block ->
        if (!AppConfig.defaultBookTreeUri.isNullOrBlank()) {
            block.resume(true)
            return@sc
        }
        val storageHelp = assets.open("storageHelp.md").bufferedReader().use { it.readText() }
        readerConfirmation(R.string.select_book_folder, storageHelp, negative = android.R.string.cancel) { yes ->
            if (!block.isActive) return@readerConfirmation
            if (yes == true) {
                localBookTreeSelectListener = {
                    localBookTreeSelectListener = null
                    if (block.isActive) block.resume(it)
                }
                localBookTreeSelect.launch { title = getString(R.string.select_book_folder) }
            } else block.resume(false)
        }
    }

    abstract fun onSearchTextChange(newText: String?)

    private fun startReadBook(book: Book) {
        startActivityForBook(book)
    }

    protected fun openShelfFile(name: String, local: FileDoc? = null, missing: (() -> Unit)? = null) {
        lifecycleScope.launch {
            runCatching {
                if (!ArchiveUtils.isArchive(name)) {
                    val book = withContext(IO) { shelfFile(name, local) }
                    if (book == null) toastOnUi(R.string.no_book_found_bookshelf) else startReadBook(book)
                    return@launch
                }
                val fileDoc = local ?: withContext(IO) { downloadedArchive(name) }
                if (fileDoc == null) {
                    if (missing != null) missing() else toastOnUi(R.string.archive_not_found)
                    return@launch
                }
                val names = withContext(IO) { archiveBooks(fileDoc) }
                when (names.size) {
                    0 -> toastOnUi(R.string.unsupport_archivefile_entry)
                    1 -> openArchiveEntry(fileDoc, names.single())
                    else -> chooseOption(R.string.start_read, names) { openArchiveEntry(fileDoc, names[it]) }
                }
            }.onFailure {
                ensureActive()
                toastOnUi(it.localizedMessage)
            }
        }
    }

    private fun openArchiveEntry(file: FileDoc, name: String) {
        lifecycleScope.launch {
            val existing = runCatching { withContext(IO) { shelfArchiveEntry(file, name) } }.getOrElse {
                ensureActive()
                toastOnUi(it.localizedMessage)
                return@launch
            }
            if (existing != null) {
                startReadBook(existing)
                return@launch
            }
            readerConfirmation(R.string.draw, getString(R.string.no_book_found_bookshelf)) { yes ->
                if (yes == true) lifecycleScope.launch {
                    runCatching { withContext(IO) { importArchiveEntry(file, name, context = coroutineContext) } }
                        .onSuccess(::startReadBook)
                        .onFailure {
                            ensureActive()
                            toastOnUi(it.localizedMessage)
                        }
                }
            }
        }
    }
}
