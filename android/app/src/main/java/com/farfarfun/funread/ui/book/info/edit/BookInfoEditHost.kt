package com.farfarfun.funread.ui.book.info.edit

import android.net.Uri
import android.os.Bundle
import androidx.viewbinding.ViewBinding
import android.view.Menu
import android.view.MenuItem
import androidx.activity.viewModels
import androidx.core.view.WindowInsetsCompat
import com.farfarfun.funread.R
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.constant.BookType
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.help.book.BookHelp
import com.farfarfun.funread.help.book.addType
import com.farfarfun.funread.help.book.isLocal
import com.farfarfun.funread.help.book.removeType
import com.farfarfun.funread.model.NativeCore
import com.farfarfun.funread.ui.book.changecover.ChangeCoverDialog
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.utils.FileUtils
import com.farfarfun.funread.utils.MD5Utils
import com.farfarfun.funread.utils.externalFiles
import com.farfarfun.funread.utils.inputStream
import com.farfarfun.funread.utils.readUri
import com.farfarfun.funread.utils.setOnApplyWindowInsetsListenerCompat
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.toastOnUi
import splitties.init.appCtx
import splitties.views.bottomPadding
import java.io.FileOutputStream

abstract class BookInfoEditHost<VB : ViewBinding> :
    VMBaseActivity<VB, BookInfoEditViewModel>(), ChangeCoverDialog.CallBack {
    override val viewModel by viewModels<BookInfoEditViewModel>()
    protected abstract fun upView(book: Book)
    protected abstract fun saveData()

    private val selectCover = registerForActivityResult(HandleFileContract()) {
        it.uri?.let { uri ->
            coverChangeTo(uri)
        }
    }

    override fun onActivityCreated(savedInstanceState: Bundle?) {
        viewModel.bookData.observe(this) { upView(it) }
        if (viewModel.bookData.value == null) {
            intent.getStringExtra("bookUrl")?.let {
                viewModel.loadBook(it)
            }
        }
        initView()
    }

    override fun onCompatCreateOptionsMenu(menu: Menu): Boolean {
        menuInflater.inflate(R.menu.book_info_edit, menu)
        return super.onCompatCreateOptionsMenu(menu)
    }

    override fun onCompatOptionsItemSelected(item: MenuItem): Boolean {
        when (item.itemId) {
            R.id.menu_save -> saveData()
        }
        return super.onCompatOptionsItemSelected(item)
    }

    private fun initView() {
        binding.root.setOnApplyWindowInsetsListenerCompat { view, windowInsets ->
            val typeMask = WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.ime()
            val insets = windowInsets.getInsets(typeMask)
            view.bottomPadding = insets.bottom
            windowInsets
        }
    }

    protected fun changeCover() {
        viewModel.bookData.value?.let {
            showDialogFragment(ChangeCoverDialog(it.name, it.author))
        }
    }

    protected fun selectImage() {
        selectCover.launch { mode = HandleFileContract.IMAGE }
    }

    protected fun save(name: String, author: String, type: Int, cover: String, intro: String) {
        val book = viewModel.book ?: return
        val oldBook = book.copy()
        book.name = name
        book.author = author
        if (NativeCore.available) {
            book.type = NativeCore.editedType(book.type, book.isLocal, type)
        } else {
            val local = if (book.isLocal) BookType.local else 0
            val bookType = when (type) {
                2 -> BookType.image or local
                1 -> BookType.audio or local
                else -> BookType.text or local
            }
            book.removeType(BookType.local, BookType.image, BookType.audio, BookType.text)
            book.addType(bookType)
        }
        book.customCoverUrl = cover.takeUnless { it == book.coverUrl }
        book.customIntro = intro.takeUnless { it == book.intro }
        BookHelp.updateCacheFolder(oldBook, book)
        viewModel.saveBook(book) {
            setResult(RESULT_OK)
            finish()
        }
    }

    private fun coverChangeTo(uri: Uri) {
        readUri(uri) { fileDoc, inputStream ->
            runCatching {
                inputStream.use {
                    var file = this.externalFiles
                    val suffix = fileDoc.name.substringAfterLast(".")
                    val fileName = uri.inputStream(this).getOrThrow().use {
                        MD5Utils.md5Encode(it) + ".$suffix"
                    }
                    file = FileUtils.createFileIfNotExist(file, "covers", fileName)
                    FileOutputStream(file).use { outputStream ->
                        inputStream.copyTo(outputStream)
                    }
                    coverChangeTo(file.absolutePath)
                }
            }.onFailure {
                appCtx.toastOnUi(it.localizedMessage)
            }
        }
    }

}