package com.farfarfun.funread.ui.book.info.edit

import android.net.Uri
import android.os.Bundle
import androidx.viewbinding.ViewBinding
import androidx.activity.viewModels
import androidx.core.view.WindowInsetsCompat
import com.farfarfun.funread.api.BookEdit
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.data.entities.Book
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
        viewModel.saveBook(BookEdit(name, author, type, cover, intro)) {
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