package com.farfarfun.funread.ui.book.info.edit

import android.os.Bundle
import androidx.viewbinding.ViewBinding
import androidx.activity.viewModels
import androidx.core.view.WindowInsetsCompat
import androidx.lifecycle.lifecycleScope
import com.farfarfun.funread.api.BookEdit
import com.farfarfun.funread.api.EditorCover
import com.farfarfun.funread.base.VMBaseActivity
import com.farfarfun.funread.data.entities.Book
import com.farfarfun.funread.ui.book.changecover.ChangeCoverDialog
import com.farfarfun.funread.ui.file.HandleFileContract
import com.farfarfun.funread.utils.setOnApplyWindowInsetsListenerCompat
import com.farfarfun.funread.utils.showDialogFragment
import com.farfarfun.funread.utils.toastOnUi
import androidx.core.view.updatePadding

abstract class BookInfoEditHost<VB : ViewBinding> :
    VMBaseActivity<VB, BookInfoEditViewModel>(), ChangeCoverDialog.CallBack {
    override val viewModel by viewModels<BookInfoEditViewModel>()
    protected abstract fun upView(book: Book)

    protected open fun coverLoading(loading: Boolean) = Unit
    private val pickerCover = EditorCover()
    protected val importingCover get() = pickerCover.loading

    private val selectCover = registerForActivityResult(HandleFileContract()) {
        val uri = it.uri ?: return@registerForActivityResult
        pickerCover.select(lifecycleScope, uri, ::coverLoading) { result ->
            result.onSuccess(::coverChangeTo).onFailure { toastOnUi(it.localizedMessage) }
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
            view.updatePadding(bottom = insets.bottom)
            windowInsets
        }
    }

    protected fun changeCover() {
        if (importingCover) return
        viewModel.bookData.value?.let {
            showDialogFragment(ChangeCoverDialog(it.name, it.author))
        }
    }

    protected fun selectImage() {
        if (importingCover) return
        selectCover.launch { mode = HandleFileContract.IMAGE }
    }

    protected fun save(name: String, author: String, type: Int, cover: String, intro: String) {
        if (importingCover) {
            toastOnUi("正在读取封面，请稍后重试")
            return
        }
        viewModel.saveBook(BookEdit(name, author, type, cover, intro)) {
            setResult(RESULT_OK)
            finish()
        }
    }
}
