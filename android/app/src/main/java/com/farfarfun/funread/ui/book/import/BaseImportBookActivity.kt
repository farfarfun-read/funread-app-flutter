package com.farfarfun.funread.ui.book.import

import android.os.Bundle
import androidx.appcompat.widget.SearchView
import androidx.lifecycle.ViewModel
import com.farfarfun.funread.R
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.api.archiveBooks
import com.farfarfun.funread.api.archivedShelfBook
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
import com.farfarfun.funread.lib.theme.primaryTextColor
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.utils.FileDoc
import com.farfarfun.funread.utils.applyTint
import com.farfarfun.funread.utils.startActivityForBook
import com.farfarfun.funread.utils.toastOnUi
import com.farfarfun.funread.utils.viewbindingdelegate.viewBinding
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlin.coroutines.resume

abstract class BaseImportBookActivity<VM : ViewModel> :
    VMBaseActivity<ActivityImportBookBinding, VM>() {

    final override val binding by viewBinding(ActivityImportBookBinding::inflate)

    private var localBookTreeSelectListener: ((Boolean) -> Unit)? = null
    protected val searchView: SearchView by lazy {
        binding.titleBar.findViewById(R.id.search_view)
    }

    val localBookTreeSelect = registerForActivityResult(HandleFileContract()) {
        it.uri?.let { treeUri ->
            AppConfig.defaultBookTreeUri = treeUri.toString()
            localBookTreeSelectListener?.invoke(true)
        } ?: localBookTreeSelectListener?.invoke(false)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        initSearchView()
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

    protected fun startReadBook(book: Book) {
        startActivityForBook(book)
    }

    protected fun onArchiveFileClick(fileDoc: FileDoc) {
        lifecycleScope.launch {
            runCatching { withContext(IO) { archiveBooks(fileDoc) } }.onSuccess { names ->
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
            val existing = withContext(IO) { archivedShelfBook(name) }
            if (existing != null) {
                startReadBook(existing)
                return@launch
            }
            readerConfirmation(R.string.draw, getString(R.string.no_book_found_bookshelf)) { yes ->
                if (yes == true) lifecycleScope.launch {
                    runCatching { withContext(IO) { importArchiveEntry(file.uri, name) } }
                        .onSuccess(::startReadBook)
                        .onFailure {
                            ensureActive()
                            toastOnUi(it.localizedMessage)
                        }
                }
            }
        }
    }

    private fun initSearchView() {
        searchView.applyTint(primaryTextColor)
        searchView.isSubmitButtonEnabled = true
        searchView.setOnQueryTextListener(object : SearchView.OnQueryTextListener {
            override fun onQueryTextSubmit(query: String?): Boolean {
                return false
            }

            override fun onQueryTextChange(newText: String?): Boolean {
                onSearchTextChange(newText)
                return false
            }
        })
    }

}
